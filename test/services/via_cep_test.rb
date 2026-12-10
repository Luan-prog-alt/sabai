require "test_helper"

class ViaCepTest < ActiveSupport::TestCase
  ADDRESS = { "logradouro" => "Rua de Teste", "bairro" => "Centro", "localidade" => "Saquarema", "uf" => "RJ" }.freeze

  test "normalizes the CEP and sends it to the fixed provider, returning allowed fields" do
    with_response(ADDRESS.merge("complemento" => "lado ímpar", "ibge" => "0000000")) do |requests|
      result = ViaCep.lookup(" 28990-000 ")

      assert_equal :found, result.status
      assert_equal({ street: "Rua de Teste", neighborhood: "Centro", city: "Saquarema", state: "RJ" }, result.address)
      assert_equal [["viacep.com.br", 443, "/ws/28990000/json/"]], requests
    end
  end

  test "rejects invalid and non scalar postal codes before making a request" do
    with_response(ADDRESS) do |requests|
      ["28990", "28990--000", "28990A00", ["28990000"]].each do |cep|
        assert_equal :invalid, ViaCep.lookup(cep).status
      end
      assert_empty requests
    end
  end

  test "returns usable city and state for a generic CEP" do
    with_response(ADDRESS.merge("logradouro" => "", "bairro" => "")) do
      result = ViaCep.lookup("28990000")
      assert_equal :partial, result.status
      assert_equal({ city: "Saquarema", state: "RJ" }, result.address)
    end
  end

  test "distinguishes an unknown CEP from malformed responses" do
    with_response({ "erro" => true }) { assert_equal :not_found, ViaCep.lookup("99999999").status }
    with_response({ "logradouro" => [] }) { assert_equal :invalid_response, ViaCep.lookup("28990000").status }
    with_response(body: "{") { assert_equal :invalid_response, ViaCep.lookup("28990000").status }
  end

  test "distinguishes timeout and unavailability" do
    with_response(error: Net::ReadTimeout.new) { assert_equal :timeout, ViaCep.lookup("28990000").status }
    with_response(error: SocketError.new) { assert_equal :unavailable, ViaCep.lookup("28990000").status }
    with_response(response: Net::HTTPServiceUnavailable.new("1.1", "503", "Unavailable")) do
      assert_equal :unavailable, ViaCep.lookup("28990000").status
    end
  end

  private

  def with_response(payload = nil, body: JSON.generate(payload), error: nil, response: nil)
    response ||= Net::HTTPOK.new("1.1", "200", "OK")
    original = Net::HTTP.method(:start)
    response.define_singleton_method(:body) { body }
    requests = []
    Net::HTTP.define_singleton_method(:start, &stub_connection(response, error, requests))
    yield requests
  ensure
    Net::HTTP.define_singleton_method(:start, original)
  end

  def stub_connection(response, error, requests)
    lambda do |host, port, **, &block|
      raise error if error

      http = Object.new
      http.define_singleton_method(:get) do |path|
        requests << [host, port, path]
        response
      end
      block.call(http)
    end
  end
end
