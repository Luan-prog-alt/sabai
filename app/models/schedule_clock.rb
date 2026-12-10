# O relógio das regras de agendamento.
# O app roda em UTC e guarda cada horário como foi digitado, sem converter fuso: "14:00" na tela é
# 14:00 no banco. Para saber se um horário já passou, o "agora" tem de ser o relógio de quem usa o
# app (config.x.schedule_time_zone), escrito do mesmo jeito. Nos testes o fuso é UTC.
module ScheduleClock
  def self.now
    local = Time.current.in_time_zone(Rails.configuration.x.schedule_time_zone)
    Time.zone.local(local.year, local.month, local.day, local.hour, local.min, local.sec)
  end

  def self.today
    now.to_date
  end

  # Último horário que ainda pode ser agendado: 12 meses à frente (config.x.schedule_max_advance).
  def self.latest
    now + Rails.configuration.x.schedule_max_advance
  end
end
