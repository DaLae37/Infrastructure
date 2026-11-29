require "fileutils"
require "json"
require "minitest/autorun"
require "open3"
require "tmpdir"
require_relative "../repository_evidence"

class ArchitectureTest < Minitest::Test
  ROOT = File.expand_path("../../..", __dir__)
  ARCH = "docs/architecture"

  def setup
    @tmp = Dir.mktmpdir
    @root = File.join(@tmp, "Infrastructure")
    @arch = File.join(@root, ARCH)
    FileUtils.mkdir_p(File.dirname(@arch))
    FileUtils.cp_r(File.join(ROOT, ARCH), @arch)
    FileUtils.cp(File.join(ROOT, "infrastructure.yaml"), @root)
    @path = File.join(@arch, "services/www.json")
    @doc = JSON.parse(File.read(@path))
    @repo = File.join(@tmp, "www.dalae37.com")
    FileUtils.mkdir_p(@repo)
    git("init", "-q")
    git("remote", "add", "origin", "https://github.com/DaLae37/www.dalae37.com.git")
    refs = @doc["evidence"].values.select { |item| item["basis"] == "repository" }
    refs.each do |source|
      path = source["ref"]
      if path.start_with?("https://")
        fixture = File.join(@repo, path.split("/blob/").last.split("/", 2).last)
        FileUtils.mkdir_p(File.dirname(fixture))
        File.write(fixture, "fixture\n")
      else
        FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
        FileUtils.cp(File.join(ROOT, path), File.join(@root, path))
      end
    end
    git("add", ".")
    git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.org", "commit", "-qm", "fixture")
    revision = git("rev-parse", "HEAD").strip
    refs.each { |source| source["ref"].sub!(%r{/blob/[a-f0-9]{40}/}, "/blob/#{revision}/") }
  end

  def teardown
    FileUtils.remove_entry_secure(@tmp)
  end

  def git(*args)
    output, status = Open3.capture2e("git", "-C", @repo, *args)
    raise output unless status.success?
    output
  end

  def verify(code, *args)
    File.write(@path, JSON.generate(@doc))
    env = { "ARCHITECTURE_OFFLINE" => "1", "ARCHITECTURE_REPOSITORIES" => @tmp }
    out, err, result = Open3.capture3(env, RbConfig.ruby, File.join(@arch, "architecture.rb"), *args)
    assert_equal code, result.exitstatus, err
    assert_empty out unless code.zero?
    code.zero? ? out : err
  end

  def test_flows_and_shared_host
    second = JSON.parse(JSON.generate(@doc))
    second["service"].merge!("id" => "service.second", "domain" => "second.example", "status" => "unknown")
    second["components"].each { |c| c["id"].sub!("component.www.", "component.second.") }
    second["deployments"].each { |d| d["component"].sub!("component.www.", "component.second.") }
    second["relationships"] = [second["relationships"].first.merge("to" => "service.www")]
    second["flows"] = [second["flows"].first.merge("path" => ["web-request"])]
    File.write(File.join(@arch, "services/second.json"), JSON.generate(second))
    assert_includes verify(0), "2 service(s)"
    assert_equal File.read(File.join(@arch, "diagrams/www-infrastructure.mmd")), verify(0, "service.www", "infrastructure")
    assert_includes verify(0, "service.second", "infrastructure"), "www.dalae37.com"
    assert_includes verify(0, "service.www", "pdf-direct"), "정적 리소스 도메인"
    assert_includes verify(0, "service.www", "pdf-viewer"), "원본 요청"
    refute_includes verify(0, "service.www", "pdf-local"), "정적 리소스 도메인"
  end

  def test_missing_and_unavailable_evidence
    page = @doc["evidence"]["page"]
    page["ref"] += ".missing"
    assert_includes verify(1), "Unknown pinned file"
    page["ref"].sub!(".missing", "")
    git("remote", "set-url", "origin", "https://github.com/Other/www.dalae37.com.git")
    assert_includes verify(2, "service.www", "infrastructure"), "NOT VERIFIED"
    @doc["deployments"].first["system"] = "system.missing"
    assert_includes verify(1), "system.missing"
  end

  def test_remote_errors
    verifier = RepositoryEvidence
    { 200 => :verified, 429 => :unverified, 503 => :unverified, nil => :unverified }.each do |code, expected|
      verifier.stub(:http_status, code) { assert_equal expected, verifier.remote_file("a", "b", "rev", "x") }
    end
    [200, 403].each do |visibility|
      probe = ->(url) { url.start_with?("https://api.github.com/") ? visibility : 404 }
      verifier.stub(:http_status, probe) do
        assert_equal visibility == 200 ? :missing : :unverified, verifier.remote_file("a", "b", "rev", "x")
      end
    end
  end

  def test_placement
    deployment = @doc["deployments"].first
    original = deployment["compose_service"]
    deployment["compose_service"] = @doc["deployments"].last["compose_service"]
    assert_includes verify(1), "differs from component evidence"
    deployment["compose_service"] = original
    deployment["system"] = "system.cloudflare-edge"
    assert_includes verify(1), "Incompatible deployment"
    systems_file = File.join(@arch, "systems.json")
    systems = JSON.parse(File.read(systems_file))
    systems.last["inventory_ref"] = "gcp.compute.api01"
    File.write(systems_file, JSON.generate(systems))
    deployment["system"] = systems.last["id"]
    assert_includes verify(1), "DNS target"
    inventory = File.join(@root, "infrastructure.yaml")
    File.write(inventory, File.read(inventory).sub("type: compute", "type: future-platform"))
    systems.last["inventory_ref"] = "aws.compute.web01"
    File.write(systems_file, JSON.generate(systems))
    assert_includes verify(2), "deployment type"
  end

  def test_status_and_evidence
    @doc["service"]["status"] = "unavailable"
    assert_includes verify(1), "contradicts observation"
    @doc["service"]["status"] = "responding"
    record = @doc["evidence"]["public-page"]
    record.merge!("http_status" => 403, "result" => "HTTP 403")
    assert_includes verify(2), "NOT VERIFIED"
    record["result"] = "HTTP 200"
    assert_includes verify(1), "Conflicting HTTP observation"
  end

  def test_visibility_state_and_references
    flow = @doc["flows"].first
    flow["public"] = false
    assert_includes verify(1, "service.www", flow["id"]), "Unknown public flow"
    flow["public"] = true
    edge = @doc["relationships"].first
    edge["public"] = false
    assert_includes verify(1), "references private"
    edge["public"] = true
    edge["to"] = "component.www.spring"
    assert_includes verify(1), "AS-IS references TO-BE"
    edge["to"] = "system.missing"
    assert_includes verify(1), "system.missing"
  end

  def test_public_text
    @doc["relationships"].first["request"] = [192, 0, 2, 1].join(".")
    assert_includes verify(1, "service.www", "infrastructure"), "Sensitive value"
  end
end
