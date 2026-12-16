module ApplicationHelper
  FLASH_VARIANTS = {
    "notice" => { variant: :success, timeout: 3000, icon: "circle-check", role: "status", live: "polite" },
    "success" => { variant: :success, timeout: 3000, icon: "circle-check", role: "status", live: "polite" },
    "info" => { variant: :info, timeout: 5000, icon: "circle-info", role: "status", live: "polite" },
    "warning" => { variant: :warning, timeout: 0, icon: "triangle-exclamation", role: "alert", live: "assertive" },
    "alert" => { variant: :error, timeout: 0, icon: "circle-exclamation", role: "alert", live: "assertive" },
    "error" => { variant: :error, timeout: 0, icon: "circle-exclamation", role: "alert", live: "assertive" }
  }.freeze

  WORKSPACE_SECTIONS = {
    "host/calendars" => :calendar,
    "host/properties" => :properties,
    "host/job_posts" => :job_board,
    "cleaner/schedules" => :schedule,
    "cleaner/confirmations" => :schedule,
    "cleaner/jobs" => :find_jobs,
    "cleaner/job_histories" => :job_history,
    "cleaner/availabilities" => :profile,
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

  def flash_entries
    flash.to_hash.filter_map do |type, message|
      next unless message.is_a?(String) && message.present?

      config = FLASH_VARIANTS[type.to_s]
      next unless config

      config.merge(type: type.to_s, message: message)
    end
  end
end
