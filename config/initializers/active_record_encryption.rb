# Chaves da criptografia de colunas (números de RG, CPF e passaporte do host).
# Em produção vêm das config vars do Heroku. Em desenvolvimento e teste, sem as variáveis, cada máquina
# deriva as próprias chaves do secret_key_base local: o banco local é fictício e nenhuma chave fica no código.
# Trocar ou perder as chaves de produção torna ilegíveis os números já gravados.
Rails.application.configure do
  local_key = lambda do |name|
    next if Rails.env.production?

    Rails.application.key_generator.generate_key("active_record_encryption.#{name}", 32).unpack1("H*")
  end

  %w[primary_key deterministic_key key_derivation_salt].each do |name|
    value = ENV["ACTIVE_RECORD_ENCRYPTION_#{name.upcase}"] || local_key.call(name)
    config.active_record.encryption.public_send("#{name}=", value)
  end
end
