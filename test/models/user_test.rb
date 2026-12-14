require "test_helper"
require_relative "../support/rating_test_helpers"

class UserTest < ActiveSupport::TestCase
  include RatingTestHelpers

  test "a complete cleaner profile needs a positive price and at least one declared neighborhood" do
    cleaner = create_user(:cleaner, "profile@example.test", price_per_cleaning: 1)
    [nil, "", "  ", " ,\t,\n"].each do |empty_list|
      cleaner.update!(neighborhoods: empty_list)
      refute_predicate cleaner, :cleaner_profile_complete?
      refute User.with_complete_cleaner_profile.exists?(cleaner.id)
    end

    cleaner.update!(neighborhoods: " , Lapa,  , Centro, ")
    assert_predicate cleaner, :cleaner_profile_complete?
    assert User.with_complete_cleaner_profile.exists?(cleaner.id)

    cleaner.update!(price_per_cleaning: 0)
    refute_predicate cleaner, :cleaner_profile_complete?
    refute User.with_complete_cleaner_profile.exists?(cleaner.id)
  end

  test "only cleaner accounts can have a complete cleaner profile" do
    %i[host admin].each do |role|
      user = create_user(role, "#{role}@example.test", price_per_cleaning: 100, neighborhoods: "Lapa")
      refute_predicate user, :cleaner_profile_complete?
      refute User.with_complete_cleaner_profile.exists?(user.id)
    end
  end

  test "available cleaners can be filtered by profile before ranking" do
    incomplete = create_rated_cleaner("Maria", ratings: [5])
    incomplete.update!(neighborhoods: nil)
    complete = create_rated_cleaner("Carla", ratings: [3])
    complete.update!(neighborhoods: "Lapa")
    starts_at = 20.days.from_now.change(hour: 10)
    available = User.available_for(starts_at, starts_at + 2.hours)

    assert_equal [incomplete, complete], available.best_rated_first.to_a
    assert_equal [complete], available.with_complete_cleaner_profile.best_rated_first.to_a
  end

  test "a cleaner without reviews has no average rating" do
    assert_nil create_rated_cleaner("Nina").average_rating
  end

  test "the average rating has one decimal and only counts the cleaner's own reviews" do
    maria = create_rated_cleaner("Maria", ratings: [5, 4, 4])
    create_rated_cleaner("Carla", ratings: [1])

    assert_in_delta 4.3, maria.average_rating
    assert_equal 3, maria.reviews.size
  end

  test "best rated first: higher average, then more reviews, and unrated cleaners last" do
    unrated = create_rated_cleaner("Nina")
    good = create_rated_cleaner("Carla", ratings: [4])
    best_once = create_rated_cleaner("Maria", ratings: [5])
    best_twice = create_rated_cleaner("Bruna", ratings: [5, 5])

    assert_equal [best_twice, best_once, good, unrated], User.cleaners.best_rated_first.to_a
  end

  test "best rated first breaks a full tie by the oldest account" do
    newer = create_rated_cleaner("Nina")
    older = create_rated_cleaner("Carla")
    older.update!(created_at: 1.year.ago)

    assert_equal [older, newer], User.cleaners.best_rated_first.to_a
  end

  test "best rated first chains after the eligible cleaners and keeps only them" do
    eligible = create_rated_cleaner("Carla", ratings: [3])
    top_rated = create_rated_cleaner("Maria", ratings: [5])
    create_rated_cleaner("Bruna", ratings: [5, 5]).update!(active: false)
    starts_at = 20.days.from_now.change(hour: 10)

    ranked = User.available_for(starts_at, starts_at + 2.hours).best_rated_first

    assert_equal [top_rated, eligible], ranked.to_a
  end
end
