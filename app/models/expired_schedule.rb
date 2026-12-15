# Tira da fila o que venceu sem resposta: pedido de limpeza que o cleaner não respondeu até o
# horário e vaga do mural que o host não fechou. Usa os mesmos métodos do fluxo normal:
# o pedido vira "declined" e a vaga vira "cancelled", com as candidaturas pendentes recusadas.
module ExpiredSchedule
  # Outra requisição pode fechar o mesmo registro ao mesmo tempo: nesse caso ele já saiu da fila.
  ALREADY_CLOSED = [Booking::InvalidTransition, JobPost::NotOpen].freeze

  def self.close!
    now = ScheduleClock.now
    close_each(Booking.pending.where(starts_at: ..now)) { |booking| booking.decline!(notify: false) }
    close_each(JobPost.open.where(starts_at: ..now)) { |job_post| job_post.cancel!(notify: false) }
  end

  def self.close_each(scope)
    scope.find_each do |record|
      yield record
    rescue *ALREADY_CLOSED
      next
    end
  end
  private_class_method :close_each
end
