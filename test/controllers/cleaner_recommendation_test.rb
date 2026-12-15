require "test_helper"
require_relative "../support/rating_test_helpers"
require_relative "../support/embedding_test_helpers"

# "Sabai recomenda" na tela de escolha do cleaner: carregado à parte, só sugere, nunca cria pedido.
class CleanerRecommendationTest < ActionDispatch::IntegrationTest
  include RatingTestHelpers
  include EmbeddingTestHelpers

  setup do
    @host = create_user(:host, "rec-host@example.test")
    @property = create_property(@host)
    @best = create_rated_cleaner("Bruna", ratings: [5])
    @other = create_rated_cleaner("Otto", ratings: [3])
    @starts_at = 10.days.from_now.change(hour: 10)
    @period = { starts_at: @starts_at.strftime("%Y-%m-%dT%H:%M"), ends_at: (@starts_at + 2.hours).strftime("%Y-%m-%dT%H:%M") }
  end

  test "the search page loads the recommendation lazily and the card suggests without creating a booking" do
    sign_in @host
    get new_host_property_booking_path(@property, @period)
    assert_select "turbo-frame#cleaner-recommendation[loading=lazy][src*='recommendation']"

    stub_recommendation { [200, recommendation_body(@other.id, "Rated 3.0 with the lower price for this period.")] }
    assert_no_difference "Booking.count" do
      get host_property_recommendation_path(@property, @period)
    end
    assert_response :success
    assert_select "turbo-frame#cleaner-recommendation #sabai-recommends", text: /Sabai recommends Otto.*Rated 3\.0.*Suggested by AI/m
    assert_select "#sabai-recommends label[for='#{ActionView::RecordIdentifier.dom_id(@other, :select)}']"
  end

  test "without the AI the best rated cleaner is suggested" do
    sign_in @host
    get host_property_recommendation_path(@property, @period)
    assert_select "#sabai-recommends", text: /Sabai recommends Bruna.*Best rated.*Suggested by rating/m
  end

  test "only the owner of the property gets a recommendation, and an invalid period shows none" do
    intruder = create_user(:host, "intruder@example.test")
    sign_in intruder
    get host_property_recommendation_path(@property, @period)
    assert_response :not_found
    sign_out intruder

    sign_in @best
    get host_property_recommendation_path(@property, @period)
    assert_redirected_to root_path
    sign_out @best

    sign_in @host
    get host_property_recommendation_path(@property, starts_at: "nonsense", ends_at: "")
    assert_response :success
    assert_select "#sabai-recommends", 0
  end
end
