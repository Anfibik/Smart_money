#!/usr/bin/env ruby
# Run from any directory: ruby scripts/check_localization.rb
require 'json'

root = File.expand_path('..', __dir__)
catalog = JSON.parse(File.read(File.join(root, 'App/Resources/Localization/Localizable.xcstrings')))
errors = []
errors << 'The source language must be English' unless catalog['sourceLanguage'] == 'en'
strings = catalog.fetch('strings')
strings.each do |key, entry|
  values = %w[en ru uk].map do |language|
    unit = entry.dig('localizations', language, 'stringUnit')
    if !unit || unit['state'] != 'translated' || unit['value'].to_s.empty?
      errors << "Missing translation: #{language} / #{key}"
    end
    unit ? unit['value'].to_s : ''
  end
  # All dynamic values use %@; the full sentence remains translatable.
  placeholders = values.map { |value| value.scan(/%\d*\$?@/).sort }
  errors << "Mismatched format arguments: #{key}" unless placeholders.uniq.size == 1
end

Dir[File.join(root, 'App/**/*.swift')].sort.each do |path|
  File.readlines(path).each_with_index do |line, index|
    next if line.lstrip.start_with?('//')
    line.scan(/AppLocalization\.(?:text|format)\("([^"\n]+)"/).flatten.each do |key|
      errors << "Missing catalog key at #{path}:#{index + 1}: #{key}" unless strings.key?(key)
    end
    # Legacy names are intentionally retained only in the display compatibility
    # resolver. The background-task name is a developer diagnostic, not UI.
    next if path.end_with?('/AppLocalization.swift')
    next if line.include?('beginBackgroundTask(withName:')
    if line.match?(/[А-Яа-яЁёІіЇїЄє]/)
      errors << "Unlocalized Cyrillic at #{path}:#{index + 1}"
    end
  end
end

abort(errors.join("\n")) unless errors.empty?
puts "Localization audit passed: #{strings.size} keys, en/ru/uk complete; UI references checked."
