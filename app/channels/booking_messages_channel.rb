# O aviso de mensagem nova de uma conversa. O nome do stream é assinado pelo servidor e começa
# pelo próprio usuário: mesmo com uma assinatura válida, ninguém escuta o stream de outra pessoa.
class BookingMessagesChannel < Turbo::StreamsChannel
  def subscribed
    stream_name = verified_stream_name_from_params
    if stream_name&.start_with?("#{current_user.to_gid_param}:") && stream_name.end_with?(":messages")
      stream_from stream_name
    else
      reject
    end
  end
end
