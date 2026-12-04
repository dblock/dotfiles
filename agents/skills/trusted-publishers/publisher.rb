# Usage: publisher.rb create|list GEM OTP [OWNER/REPO]. Configures or lists a gem's RubyGems trusted publishers.
# Reads the API key from ~/.config/rubygems/trusted_publishers_key and never prints it.
require 'json'
require 'net/http'

action, gem, otp, repository = ARGV
repository ||= "dblock/#{gem}"
valid = %w[create list].include?(action) && gem.to_s.match?(/\A[\w.-]+\z/) && otp.to_s.match?(/\A\d{6}\z/) &&
        repository.match?(%r{\A[\w.-]+/[\w.-]+\z})
abort 'Usage: publisher.rb create|list GEM OTP [OWNER/REPO].' unless valid

owner, name = repository.split('/')
key = File.read(File.expand_path('~/.config/rubygems/trusted_publishers_key')).strip
uri = URI("https://rubygems.org/api/v1/gems/#{gem}/trusted_publishers")
request = action == 'create' ? Net::HTTP::Post.new(uri) : Net::HTTP::Get.new(uri)
request['Authorization'] = key
request['OTP'] = otp
request['Accept'] = 'application/json'
if action == 'create'
  request['Content-Type'] = 'application/json'
  request.body = {
    trusted_publisher_type: 'OIDC::TrustedPublisher::GitHubAction',
    trusted_publisher: {
      repository_owner: owner,
      repository_name: name,
      workflow_filename: 'release.yml',
      environment: 'release',
      workflow_repository_owner: 'dblock',
      workflow_repository_name: 'ruby-gem-release'
    }
  }.to_json
end

response = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(request) }
puts "HTTP #{response.code}"
puts response.body
