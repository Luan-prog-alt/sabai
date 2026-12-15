module ApplicationHelper
  WORKSPACE_SECTIONS = {
    "host/calendars" => :calendar,
    "host/properties" => :properties,
    "host/job_posts" => :job_board,
    "cleaner/schedules" => :schedule,
    "cleaner/confirmations" => :schedule,
    "cleaner/jobs" => :find_jobs,
    "cleaner/job_histories" => :job_history,
    "cleaner/availabilities" => :availability,
    "cleaner/profiles" => :profile,
    "cleaner/plans" => :plan,
    "support_tickets" => :help_support,
    "faqs" => :help_support,
    "assistants" => :help_support,
    "searches" => :search
  }.freeze

  def workspace_section
    case controller_path
    when "host/bookings" then host_bookings_section
    when "cleaner/bookings" then action_name == "index" ? :overview : :requests
    else WORKSPACE_SECTIONS[controller_path]
    end
  end

  def host_bookings_section
    case action_name
    when "index" then :overview
    when "new", "create", "find_cleaners" then :find_cleaners
    else :cleanings
    end
  end

  def workspace_link(section)
    { data: { workspace_section: section }, aria: { current: ("page" if workspace_section == section) } }
  end
end
