#!/usr/bin/env ruby
require 'digest'

# With --stdin, also verify that the anonymous HTTPS response is exactly the
# reviewed source. This is a content regression check, not a legal review.
source = File.read(File.expand_path('../docs/privacy/index.html', __dir__), encoding: 'UTF-8')
html = ARGV.include?('--stdin') ? STDIN.read.force_encoding('UTF-8') : source
abort 'Privacy page differs from reviewed source' unless Digest::SHA256.hexdigest(html) == Digest::SHA256.hexdigest(source)
abort 'Invalid UTF-8' unless html.valid_encoding?
abort 'Draft markers remain' if html.match?(/noindex|class="draft"|Draft for approval|must be agreed|перед публикацией/)
abort 'Executable or embedded content found' if html.match?(/<script|<iframe|<form|\bsrc\s*=|\bon\w+\s*=/i)
sections = html.scan(/<section id="(ru|uk|en)" lang="\1">(.*?)<\/section>/m)
abort 'Expected three language sections' unless sections.map(&:first).sort == %w[en ru uk]
sections.each do |language, content|
  abort "Missing navigation: #{language}" unless html.include?("href=\"##{language}\"")
  abort "Missing owner: #{language}" unless content.include?('Филобоков Андрей Павлович')
  abort "Missing email: #{language}" unless content.include?('mailto:fibiknew@gmail.com')
  abort "Missing date: #{language}" unless content.include?('datetime="2026-09-28"')
  abort "Missing retention: #{language}" unless content.match?(/12 (?:месяцев|місяців|months)/)
  abort "Missing hosting disclosure: #{language}" unless content.include?('GitHub Pages')
  abort "Missing mail provider: #{language}" unless content.include?('Gmail (Google)')
end
html.scan(/href="([^"]+)"/).flatten.each do |href|
  abort "Unexpected link: #{href}" unless [
    '#ru', '#uk', '#en', 'mailto:fibiknew@gmail.com',
    'https://policies.google.com/privacy',
    'https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement'
  ].include?(href)
end
puts "Privacy page checks passed: ru/uk/en, contacts, date, retention, hosting; SHA256 #{Digest::SHA256.hexdigest(html)}"
