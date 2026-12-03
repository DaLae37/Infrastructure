require "net/http"
require "open3"
require "openssl"
require "uri"

module RepositoryEvidence
  module_function

  def github_origin(url)
    match = url.strip.match(%r{\A(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)([\w.-]+/[\w.-]+)\z}i)
    match[1].sub(/\.git\z/i, "").downcase if match
  end

  def git(directory, *args)
    Open3.capture3("git", "-C", directory, *args)
  end

  def checkouts(repo, parent)
    configured = ENV["ARCHITECTURE_REPOSITORIES"]
    return configured.split(File::PATH_SEPARATOR).map { |dir| File.join(dir, repo) } if configured

    [File.join(parent, repo)] + Dir.glob(File.join("*", repo), base: parent).map { |path| File.join(parent, path) }
  end

  def verify(owner, repo, revision, path, directories)
    Array(directories).each do |directory|
      next unless File.exist?(File.join(directory, ".git"))
      origin, _, status = git(directory, "remote", "get-url", "origin")
      if status.success? && github_origin(origin) == "#{owner}/#{repo}".downcase
        type, _, found = git(directory, "cat-file", "-t", revision)
        if found.success? && type.strip == "commit"
          entry, _, listed = git(directory, "ls-tree", "-z", revision, "--", path)
          if listed.success?
            mode, object, oid = entry.split("\t", 2).first.to_s.split(" ")
            return :missing unless %w[100644 100755].include?(mode) && object == "blob"
            return :verified if git(directory, "cat-file", "-e", oid).last.success?
          end
        end
      end
    end
    return :unverified if ENV["ARCHITECTURE_OFFLINE"] == "1"

    remote_file(owner, repo, revision, path)
  end

  def http_status(url)
    uri = URI(url)
    Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 4, read_timeout: 6) do |http|
      http.head(uri.request_uri, "User-Agent" => "Infrastructure-architecture").code.to_i
    end
  rescue SocketError, SystemCallError, Timeout::Error, IOError, OpenSSL::SSL::SSLError, Net::HTTPBadResponse
    nil
  end

  def remote_file(owner, repo, revision, path)
    status = http_status("https://raw.githubusercontent.com/#{owner}/#{repo}/#{revision}/#{path}")
    return :verified if status == 200
    # A private repository can also return 404 to an anonymous request.
    if status == 404 && http_status("https://api.github.com/repos/#{owner}/#{repo}") == 200
      return :missing
    end
    :unverified
  end
end
