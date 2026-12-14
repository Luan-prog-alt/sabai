# Teto diário de chamadas do chat da landing à OpenAI. O chat é público: sem isto, um script decide a fatura.
# Ao chegar no teto, o chat segue respondendo pela ajuda, sem LLM, até o dia virar.
# A conta junta o que a observabilidade já gravou no banco (vale entre processos e depois de um reinício,
# com até um minuto de atraso) e o que este processo chamou hoje (vale na hora). Nada novo é guardado.
# O teto é aproximado: com mais de um processo, cada um pode passar o que cabe em um minuto de chamadas,
# e uma gravação da observabilidade que falhe some da conta depois de um reinício.
# VISITOR_CHAT_DAILY_CALLS=0 desliga o LLM do chat, que segue respondendo pelo texto público.
class VisitorBudget
  DEFAULT_DAILY_CALLS = 300
  KIND = "visitor_chat_llm".freeze

  @mutex = Mutex.new
  @local = { day: nil, calls: 0 }

  class << self
    def daily_calls
      Integer(ENV.fetch("VISITOR_CHAT_DAILY_CALLS", DEFAULT_DAILY_CALLS), exception: false) || DEFAULT_DAILY_CALLS
    end

    def available?
      spent < daily_calls
    end

    # Reserva uma chamada, no processo e na observabilidade. false quando o teto do dia já foi atingido.
    # Conferir e contar acontecem juntos: duas threads não passam as duas pela última vaga.
    def spend?
      seen = recorded
      @mutex.synchronize do
        return false if [seen, today_local[:calls]].max >= daily_calls

        today_local[:calls] += 1
      end
      Observability::Collector.record(kind: KIND, name: "call")
      true
    end

    def spent
      [recorded, @mutex.synchronize { today_local[:calls] }].max
    end

    def reset!
      @mutex.synchronize { @local = { day: nil, calls: 0 } }
    end

    private

    def today_local
      today = now.to_date
      @local = { day: today, calls: 0 } unless @local[:day] == today
      @local
    end

    # Se a leitura falhar, vale a conta do processo: o chat não cai por causa do contador.
    def recorded
      MetricRollup.where(kind: KIND, bucket_at: now.beginning_of_day..).sum(:count)
    rescue ActiveRecord::ActiveRecordError
      0
    end

    # O dia vira à meia-noite do fuso do produto, não do servidor.
    def now
      Time.current.in_time_zone(Rails.configuration.x.schedule_time_zone)
    end
  end
end
