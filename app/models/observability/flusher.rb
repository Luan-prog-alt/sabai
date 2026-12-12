module Observability
  # Leva para o banco o que o Collector somou. Roda no fim de uma requisição ou de um job, no máximo
  # uma vez por minuto em cada processo, e de novo quando o processo termina. Sem thread e sem job:
  # funciona com ou sem worker da fila. Uma falha aqui nunca derruba a requisição.
  class Flusher
    INTERVAL = 60
    PURGE_INTERVAL = 3600
    ROLLUP_RETENTION = 7.days
    ERROR_RETENTION = 90.days

    @mutex = Mutex.new
    @flushed_at = nil
    @purged_at = nil

    class << self
      attr_writer :automatic

      # Desligado nos testes, que gravam quando querem com flush!. O padrão não depende de estado
      # guardado na classe, para continuar valendo depois de um recarregamento em desenvolvimento.
      def automatic
        @automatic.nil? ? !Rails.env.test? : @automatic
      end

      def flush_if_due
        flush! if automatic && due?(:@flushed_at, INTERVAL)
      end

      # Devolve o que não conseguiu gravar: vazio quando tudo foi para o banco.
      # Cada gravação por si, e os erros primeiro: é num incidente que o banco mais falha,
      # e é nele que os grupos de erro mais importam.
      def flush!
        rollups, errors = Collector.drain
        failed = []
        failed << :errors unless attempt { ErrorGroup.add_up(errors) }
        failed << :metrics unless attempt { MetricRollup.add_up(rollups) }
        attempt { purge! } if due?(:@purged_at, PURGE_INTERVAL)
        failed
      end

      def purge!
        MetricRollup.where(bucket_at: ...ROLLUP_RETENTION.ago).delete_all
        ErrorGroup.where(last_seen_at: ...ERROR_RETENTION.ago).delete_all
      end

      private

      def attempt
        yield
        true
      rescue StandardError => e
        Rails.logger.warn("Observability flush failed: #{e.class}")
        false
      end

      def due?(mark, interval)
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        @mutex.synchronize do
          last = instance_variable_get(mark)
          next false if last && now - last < interval

          instance_variable_set(mark, now)
          true
        end
      end
    end
  end
end
