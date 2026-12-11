class AddCalendarSettingsToProperties < ActiveRecord::Migration[8.1]
  def change
    add_column :properties, :check_in_minute, :integer, default: 900, null: false
    add_column :properties, :check_out_minute, :integer, default: 660, null: false
    add_column :properties, :cleaning_duration_minutes, :integer, default: 120, null: false
    add_column :properties, :cleaning_buffer_minutes, :integer, default: 30, null: false

    add_check_constraint :properties, "check_in_minute BETWEEN 0 AND 1439 AND check_out_minute BETWEEN 0 AND 1439",
                         name: "properties_calendar_clock_minutes"
    add_check_constraint :properties, "cleaning_duration_minutes > 0 AND cleaning_buffer_minutes >= 0",
                         name: "properties_calendar_cleaning_minutes"
  end
end
