# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc
]

# Map previews and property forms submit components of a private address.
Rails.application.config.filter_parameters += %w[
  property.address property.street property.postal_code property.access_instructions
]

# O texto das conversas e dos tickets não vai para o log.
Rails.application.config.filter_parameters += %w[
  message.body support_ticket.subject support_ticket.body support_ticket_message.body
]

# A pergunta feita ao assistente de ajuda também fica fora do log.
Rails.application.config.filter_parameters += %w[assistant.question]

# O chat público da landing: a chave inteira, para o texto não ir ao log em nenhuma forma do parâmetro.
Rails.application.config.filter_parameters += [/\Avisitor_chat\z/]

# O que a pessoa digita na busca do topo fica fora do log do Rails (só o parâmetro "q", e q[...]).
# O roteador do Heroku ainda registra a URL, e o log de SQL em nível debug mostra o texto.
Rails.application.config.filter_parameters += [/\Aq(\z|\[|%5B)/i]

# Perfil: contato, endereço, documentos e seus números ficam fora do log. Os números também entram
# nos filtros pelo encrypts, mas só depois que o model carrega: aqui a regra vale desde o boot.
Rails.application.config.filter_parameters += %w[
  user.phone user.address user.postal_code user.rg_number user.cpf_number user.passport_number
  user.rg_document user.cpf_document user.passport_document
]
