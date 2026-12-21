# frozen_string_literal: true

require 'json'
require 'open3'
require 'tempfile'
require 'time'

# Binds a successful staging rollout to a version and verifies it before promotion.
class CaptchaDemoRelease
  VERSION_FORMAT = /\A[0-9]{2}(?:\.(?:0|[1-9][0-9]*)){3}\z/
  STAGING_BRANCH = %r{\A(?:feature|hotfix)/[^/]+\z}
  GIT_SHA = /\A[a-f0-9]{40}\z/
  IMAGE_DIGEST = /\Asha256:[a-f0-9]{64}\z/

  def check_version
    if staging_deployment || ecr_tag_digest(version)
      abort "VERSION #{version} is already reserved. Retry a failed publishing job or bump VERSION."
    end

    tag = candidate_tag
    write_outputs('version' => version, 'candidate_tag' => tag, 'candidate_digest' => ecr_tag_digest(tag))
  end

  def publish_staging
    release = {
      'version' => version,
      'commit' => ENV.fetch('GITHUB_SHA'),
      'tree' => source_tree,
      'digest' => digest!(ENV.fetch('IMAGE_DIGEST')),
      'built_at' => Time.iso8601(ENV.fetch('BUILT_AT')).utc.iso8601,
      'run_id' => Integer(ENV.fetch('GITHUB_RUN_ID'))
    }
    deployment = staging_deployment
    if deployment && release_payload(deployment).slice(*release.keys) != release
      abort "VERSION #{version} is reserved for a different staging run or image."
    end

    digest = release.fetch('digest')
    unless ecr_tag_digest(candidate_tag) == digest
      abort "The candidate tag for VERSION #{version} does not match the staged digest."
    end

    published_digest = matching_published_digest(deployment, digest)
    # Reserve the verified digest first so a failed publishing job can resume.
    deployment ||= create_deployment('staging', release.merge('staged_at' => utc_now))
    publish_tag(digest) unless published_digest
    record_success(deployment)
  end

  def verify_staging
    verify_version_changed if ENV.fetch('GITHUB_EVENT_NAME') == 'push'
    deployment = staging_deployment or abort "No staging deployment record exists for VERSION #{version}."
    release = release_payload(deployment)
    verify_staging_run(deployment, release)
    verify_source(release)
    unless ecr_tag_digest(version) == release.fetch('digest')
      abort "The ECR tag for VERSION #{version} does not match the staged digest."
    end

    write_outputs(release.slice('version', 'digest'))
  end

  def record_production
    deployment = staging_deployment or abort "No staging deployment record exists for VERSION #{version}."
    release = release_payload(deployment)
    unless release.fetch('digest') == digest!(ENV.fetch('IMAGE_DIGEST'))
      abort "The production digest does not match the staging record for VERSION #{version}."
    end

    record = release.merge('production_commit' => ENV.fetch('GITHUB_SHA'), 'deployed_at' => utc_now,
                           'production_run_id' => Integer(ENV.fetch('GITHUB_RUN_ID')))
    record_success(create_deployment('production', record))
  end

  private

  def version
    @version ||= File.read(File.expand_path('../VERSION', __dir__)).delete_suffix("\n").tap do |value|
      unless VERSION_FORMAT.match?(value) && value.length <= 128
        abort 'VERSION must contain one YY.MAJOR.MINOR.PATCH value that fits an ECR tag.'
      end
    end
  rescue Errno::ENOENT
    abort 'Add a root VERSION file before deploying.'
  end

  def candidate_tag
    tag = "candidate-#{version}"
    abort 'VERSION is too long for the ECR candidate tag.' if tag.length > 128

    tag
  end

  def verify_version_changed
    before = ENV.fetch('PREVIOUS_COMMIT')
    abort 'Expected the previous main commit SHA.' unless GIT_SHA.match?(before)
    return if git_output('ls-tree', before, '--', 'VERSION').empty?
    return if git_output('show', "#{before}:VERSION").delete_suffix("\n") != version

    abort "VERSION #{version} must change on each release to main."
  end

  def staging_deployment
    records = github_list("deployments?task=captcha-demo-release-#{version}&environment=staging")
    abort "Multiple staging deployment records exist for VERSION #{version}." if records.length > 1

    records.first
  end

  def release_payload(deployment)
    release = deployment_payload(deployment)
    unless release.is_a?(Hash) && release.values_at('version', 'commit') == [version, deployment['sha']]
      abort "The staging record does not identify VERSION #{version} and its source commit."
    end

    unless release.values_at('commit', 'tree').all? { |value| GIT_SHA.match?(value.to_s) }
      abort "The staging record has an invalid source commit or tree for VERSION #{version}."
    end

    run_id = release['run_id']
    unless run_id.is_a?(Integer) && run_id.positive?
      abort "The staging record has an invalid run ID for VERSION #{version}."
    end

    digest!(release['digest'])
    release
  end

  def verify_staging_run(deployment, release)
    run_id = release.fetch('run_id')
    attempt = successful_staging_attempt(deployment, run_id)
    run = github_api("#{github_repo}/actions/runs/#{run_id}/attempts/#{attempt}")
    expected = {
      'id' => run_id, 'run_attempt' => attempt, 'status' => 'completed',
      'conclusion' => 'success', 'head_sha' => release.fetch('commit')
    }
    return if run.slice(*expected.keys) == expected &&
              run['path'].to_s.split('@', 2).first == '.github/workflows/staging.yml' &&
              run.dig('head_repository', 'id') == Integer(ENV.fetch('GITHUB_REPOSITORY_ID')) &&
              STAGING_BRANCH.match?(run['head_branch'].to_s) && %w[push workflow_dispatch].include?(run['event'])

    abort "VERSION #{version} has no successful staging run for the recorded commit."
  end

  def successful_staging_attempt(deployment, run_id)
    status = github_list(status_endpoint(deployment)).max_by { |entry| entry.fetch('id') }
    attempt_url = %r{\A#{Regexp.escape(run_url(run_id))}/attempts/([1-9][0-9]*)\z}
    attempt = attempt_url.match(status&.fetch('log_url', '').to_s)
    return Integer(attempt[1]) if status&.fetch('state') == 'success' && attempt

    abort "VERSION #{version} has no successful staging publication."
  end

  def verify_source(release)
    sha = release.fetch('commit')
    commit = github_api("#{github_repo}/git/commits/#{sha}")
    return if commit['sha'] == sha && commit.dig('tree', 'sha') == release.fetch('tree') && release['tree'] == source_tree

    abort "VERSION #{version} was staged from a different source tree than main. Stage a new version."
  end

  def matching_published_digest(deployment, expected_digest)
    published_digest = ecr_tag_digest(version)
    return unless published_digest
    return published_digest if deployment && published_digest == expected_digest

    abort "ECR already has a different or unrecorded image for VERSION #{version}."
  end

  def ecr_tag_digest(tag)
    result = ecr('batch-get-image', '--image-ids', "imageTag=#{tag}")
    images = result.fetch('images')
    failures = result.fetch('failures', [])

    case [images.length, failures.length]
    when [1, 0]
      image = images.first
      return digest!(image.dig('imageId', 'imageDigest')) if image.dig('imageId', 'imageTag') == tag
    when [0, 1]
      failure = failures.first
      return if failure['failureCode'] == 'ImageNotFound' && failure.dig('imageId', 'imageTag') == tag
    end

    abort "Could not verify ECR tag #{tag}."
  end

  def publish_tag(digest)
    image = ecr('batch-get-image', '--image-ids', "imageDigest=#{digest}").fetch('images').first
    abort "ECR is missing the staged digest #{digest}." unless image&.dig('imageId', 'imageDigest') == digest

    image_id = { 'imageTag' => version, 'imageDigest' => digest }
    payload = image_id.merge('imageManifest' => image.fetch('imageManifest'),
                             'imageManifestMediaType' => image['imageManifestMediaType']).compact
    Tempfile.create('captcha-demo-ecr-release') do |input|
      input.write(JSON.generate(payload))
      input.flush
      result = ecr('put-image', '--cli-input-json', "file://#{input.path}")
      abort "ECR could not publish VERSION #{version}." unless result.dig('image', 'imageId') == image_id
    end
  end

  def create_deployment(environment, release)
    ref = ENV.fetch('GITHUB_SHA')
    deployment = github_post('deployments', {
      'ref' => ref, 'task' => "captcha-demo-release-#{version}", 'environment' => environment,
      'auto_merge' => false, 'required_contexts' => [], 'payload' => release
    })
    return deployment if deployment['sha'] == ref && deployment_payload(deployment) == release

    abort "GitHub did not persist the #{environment} deployment for VERSION #{version}."
  end

  def deployment_payload(deployment)
    payload = deployment.fetch('payload')
    payload.is_a?(String) ? JSON.parse(payload) : payload
  end

  def record_success(deployment)
    log_url = "#{run_url(Integer(ENV.fetch('GITHUB_RUN_ID')))}/attempts/#{Integer(ENV.fetch('GITHUB_RUN_ATTEMPT'))}"
    status = github_post(status_endpoint(deployment), { 'state' => 'success', 'log_url' => log_url, 'auto_inactive' => false })
    return if status['state'] == 'success' && status['log_url'] == log_url

    abort "GitHub did not mark the deployment for VERSION #{version} successful."
  end

  def status_endpoint(deployment)
    "deployments/#{Integer(deployment.fetch('id'))}/statuses"
  end

  def github_repo
    "repos/#{ENV.fetch('GITHUB_REPOSITORY')}"
  end

  def run_url(run_id)
    "#{ENV.fetch('GITHUB_SERVER_URL')}/#{ENV.fetch('GITHUB_REPOSITORY')}/actions/runs/#{run_id}"
  end

  def github_list(endpoint)
    github_api('--paginate', '--slurp', "#{github_repo}/#{endpoint}").flatten(1)
  end

  def github_post(endpoint, payload)
    github_api('--method', 'POST', "#{github_repo}/#{endpoint}", '--input', '-', stdin_data: JSON.generate(payload))
  end

  def github_api(*arguments, **options)
    result = Open3.capture2('gh', 'api', '--header', 'Accept: application/vnd.github+json', *arguments, **options)
    json_response('GitHub API', result)
  end

  def ecr(operation, *args)
    result = Open3.capture2('aws', '--no-cli-pager', 'ecr', operation,
                            '--repository-name', ENV.fetch('ECR_REPOSITORY'), '--output', 'json', *args)
    json_response("ECR #{operation}", result)
  end

  def digest!(value)
    abort 'Expected a SHA-256 image digest.' unless value.is_a?(String) && IMAGE_DIGEST.match?(value)

    value
  end

  def source_tree
    git_output('rev-parse', 'HEAD^{tree}').strip
  end

  def utc_now
    Time.now.utc.iso8601
  end

  def git_output(operation, *arguments)
    result = Open3.capture2('git', '--no-pager', '--no-replace-objects', operation, *arguments)
    checked_output("git #{operation}", result)
  end

  def json_response(description, result)
    JSON.parse(checked_output(description, result))
  rescue JSON::ParserError
    abort "#{description} returned invalid JSON."
  end

  def checked_output(description, result)
    output, status = result
    abort "#{description} failed." unless status.success?

    output
  end

  def write_outputs(outputs)
    File.open(ENV.fetch('GITHUB_OUTPUT'), 'a') do |file|
      outputs.each { |name, value| file.puts "#{name}=#{value}" }
    end
  end
end

if $PROGRAM_NAME == __FILE__
  release = CaptchaDemoRelease.new
  case ARGV.first
  when 'check-version' then release.check_version
  when 'publish-staging' then release.publish_staging
  when 'verify-staging' then release.verify_staging
  when 'record-production' then release.record_production
  else abort 'Choose a release workflow step.'
  end
end
