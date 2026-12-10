require "net/http"

class ViaCep
  HOST = "viacep.com.br"
  HTTP_OPTIONS = { use_ssl: true, open_timeout: 2, read_timeout: 3, max_retries: 0 }.freeze
  ADDRESS_FIELDS = { street: "logradouro", neighborhood: "bairro", city: "localidade", state: "uf" }.freeze
  Result = Data.define(:status, :address)

  def self.lookup(value)
    new.lookup(value)
  end

  def lookup(value)
    cep = normalize(value)
    return Result.new(:invalid, {}) unless cep

    response = Net::HTTP.start(HOST, 443, **HTTP_OPTIONS) { |http| http.get("/ws/#{cep}/json/") }
    response.is_a?(Net::HTTPSuccess) ? parse(response.body) : Result.new(:unavailable, {})
  rescue Net::OpenTimeout, Net::ReadTimeout
    Result.new(:timeout, {})
  rescue JSON::ParserError
    Result.new(:invalid_response, {})
  rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::HTTPBadResponse
    Result.new(:unavailable, {})
  end

  private

  def normalize(value)
    return unless value.is_a?(String) && value.strip.match?(/\A[0-9]{5}-?[0-9]{3}\z/)

    value.strip.delete("-")
  end

  def parse(body)
    payload = JSON.parse(body.to_s)
    return Result.new(:invalid_response, {}) unless payload.is_a?(Hash)
    return Result.new(:not_found, {}) if [true, "true"].include?(payload["erro"])
    return Result.new(:invalid_response, {}) unless address_payload?(payload)

    address = ADDRESS_FIELDS.transform_values { |key| payload[key]&.strip.presence }.compact
    status = address.size == ADDRESS_FIELDS.size ? :found : :partial
    Result.new(status, address)
  end

  def address_payload?(payload)
    ADDRESS_FIELDS.values.any? { |key| payload.key?(key) } &&
      ADDRESS_FIELDS.values.all? { |key| payload[key].nil? || payload[key].is_a?(String) }
  end
end
