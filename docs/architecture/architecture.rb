require "date"
require "ipaddr"
require "json"
require "yaml"
require_relative "repository_evidence"

ROOT = File.expand_path("../..", __dir__)
UNVERIFIED = []

def check(condition, message)
  abort "FAIL: #{message}" unless condition
end

def index(records)
  records.each_with_object({}) do |record, result|
    id = record.fetch("id")
    check(id.is_a?(String) && id.match?(/\A[a-z0-9][a-z0-9.-]*\z/), "Invalid ID")
    check(!result.key?(id), "Duplicate ID: #{id}")
    result[id] = record
  end
end

def fields(record, required, optional = [])
  missing = required - record.keys
  extra = record.keys - required - optional
  check(missing.empty?, "Missing fields: #{missing.join(', ')}")
  check(extra.empty?, "Unexpected fields: #{extra.join(', ')}")
end

def check_record(record, required, optional = [])
  fields(record, %w[state public] + required, optional)
  check(%w[as_is to_be].include?(record["state"]), "Invalid state")
  check([true, false].include?(record["public"]), "Invalid visibility")
  ((required + optional) - %w[evidence path]).each do |key|
    next unless record.key?(key)
    value = record[key]
    check(value.is_a?(String) && !value.strip.empty? && !value.match?(/[\r\n]/), "Invalid field: #{key}")
  end
end

def check_link(record, target)
  check(record["state"] == "to_be" || target["state"] == "as_is", "AS-IS references TO-BE: #{target['id']}")
  check(!record["public"] || target["public"], "Public record references private record: #{target['id']}")
end

def inventory_resource(inventory, ref)
  check(ref.match?(/\A[\w-]+(?:\.[\w-]+)+\z/), "Invalid inventory path")
  resource = inventory.dig(*ref.split("."))
  check(resource.is_a?(Hash), "Unknown inventory resource: #{ref}")
  resource
end

def check_inventory_links(inventory, record = inventory, path = [])
  if record.key?("network_ref")
    network = inventory_resource(inventory, record.fetch("network_ref"))
    check(network["type"] == "network", "Invalid network for #{path.join('.')}")
  end
  host = record
  ancestors = [path.join(".")]
  while host.key?("hosted_on")
    ref = host.fetch("hosted_on")
    check(!ancestors.include?(ref), "Cyclic placement: #{ref}")
    ancestors << ref
    host = inventory_resource(inventory, ref)
    check(host.key?("type"), "Expected a host resource: #{ref}")
  end
  record.each do |key, value|
    check_inventory_links(inventory, value, path + [key]) if value.is_a?(Hash)
  end
end

def check_public_text(text)
  patterns = [
    /\b(?:\d{1,3}\.){3}\d{1,3}\b/,
    /-----BEGIN [\w ]*PRIVATE KEY-----|\b(?:AKIA|ASIA)[A-Z0-9]{16}\b|\bgh[pousr]_[A-Za-z0-9]{20,}/,
    /(?:password|api[_-]?key|token|secret[_-]?key)["']?\s*[:=]\s*["']?\S/i,
    /\.lambda-url\.|\.cloudfront\.net\b|\barn:(?:aws|aws-[a-z-]+):[a-z0-9-]+:|\/opt\/dalae37\//i
  ]
  check(patterns.none? { |pattern| text.match?(pattern) }, "Sensitive value in public data")
  text.scan(/(?<![\w:])[0-9a-f:]*:[0-9a-f:]+(?![\w:])/i).each do |candidate|
    next unless candidate.count(":") >= 2
    begin
      check(!IPAddr.new(candidate).ipv6?, "Sensitive value in public data")
    rescue IPAddr::InvalidAddressError
      next
    end
  end
end

def check_evidence(sources, inventory)
  sources.each_value do |source|
    ref = source.fetch("ref")
    case source.fetch("basis")
    when "inventory"
      fields(source, %w[basis ref])
      inventory_resource(inventory, ref)
    when "repository"
      fields(source, %w[basis ref], %w[compose_service])
      remote = ref.match(%r{\Ahttps://github\.com/([\w-]+)/([\w.-]+)/blob/([0-9a-f]{40})/([\w./-]+)\z})
      path = remote ? remote[4] : ref
      check(path.match?(%r{\A[\w.-]+(?:/[\w.-]+)*\z}) && (path.split("/") & %w[. .. .git]).empty?,
            "Invalid repository path")
      if remote
        check(!source.key?("compose_service"), "Compose evidence requires a local Compose file")
        check(!%w[. ..].include?(remote[2]), "Invalid repository name")
        directories = RepositoryEvidence.checkouts(remote[2], File.dirname(ROOT))
        result = RepositoryEvidence.verify(*remote.captures, directories)
        check(result != :missing, "Unknown pinned file: #{ref}")
        UNVERIFIED << ref if result == :unverified
      else
        file = File.join(ROOT, path)
        check(File.file?(file) && File.realpath(file).start_with?(ROOT + "/") &&
              File.realpath(file) != File.join(ROOT, "infrastructure.private.yaml"), "Unknown or private repository file: #{ref}")
        if source.key?("compose_service")
          check(File.basename(file) == "compose.yaml" && YAML.safe_load(File.read(file)).fetch("services").key?(source["compose_service"]),
                "Unknown Compose service in component evidence")
        end
      end
    when "public_response", "provider_api", "runtime"
      optional = source["basis"] == "public_response" ? %w[http_status] : %w[observed_status]
      fields(source, %w[basis ref checked_at result], optional)
      Date.iso8601(source.fetch("checked_at"))
      check(!source.fetch("result").empty?, "Missing observation: #{ref}")
      if source.key?("http_status")
        code = source["http_status"]
        check(code.is_a?(Integer) && (100..599).cover?(code), "Invalid HTTP status")
        reported = source["result"].scan(/\bHTTP\s+(\d{3})\b/i).flatten
        check(reported.all? { |value| value.to_i == code }, "Conflicting HTTP observation")
      elsif source.key?("observed_status")
        check(%w[responding unavailable unknown].include?(source["observed_status"]), "Invalid observation")
      end
    else
      abort "Unknown evidence basis: #{source['basis']}"
    end
  end
end

def check_status(service, sources)
  return if service["status"] == "unknown"
  observations = service.fetch("evidence").map { |id| sources.fetch(id) }.select do |source|
    %w[public_response runtime].include?(source["basis"])
  end
  check(service["state"] == "as_is" && !observations.empty?, "Service status requires an AS-IS observation")
  latest = observations.map { |source| Date.iso8601(source["checked_at"]) }.max
  statuses = observations.select { |source| Date.iso8601(source["checked_at"]) == latest }.map do |source|
    if source["basis"] == "runtime"
      source["observed_status"]
    else
      uri = URI.parse(source["ref"])
      check(uri.is_a?(URI::HTTP) && uri.host == service["domain"], "Observation domain differs from service")
      case source["http_status"]
      when 200..299 then "responding"
      when 503 then "unavailable"
      end
    end
  end.compact - ["unknown"]
  check((statuses - [service["status"]]).empty?, "Service status contradicts observation: #{service['id']}")
  UNVERIFIED << "#{service['id']} response status" if statuses.empty?
end

def check_host(deployment, component, system, inventory, sources)
  resource = inventory_resource(inventory, system["inventory_ref"])
  hosts = %w[compute vm physical-server container-runtime cluster]
  compatible = case component["type"]
               when "container" then hosts
               when "application" then hosts + %w[serverless-compute]
               when "database" then hosts + %w[database database-server]
               when "external-function" then %w[serverless-compute]
               when "external-endpoint" then []
               end
  known_resources = hosts + %w[serverless-compute database database-server dns network subnet cdn object-storage]
  if compatible && known_resources.include?(resource["type"])
    check(compatible.include?(resource["type"]), "Incompatible deployment: #{component['id']} on #{system['id']}")
  else
    UNVERIFIED << "#{component['id']} deployment type"
  end
  deployment["evidence"].map { |id| sources.fetch(id) }.each do |source|
    next unless source["basis"] == "inventory"
    record = inventory_resource(inventory, source["ref"])
    next unless record["fqdn"] && record["target"]
    target = inventory_resource(inventory, record["target"])
    next unless hosts.include?(target["type"])
    check(record["target"] == system["inventory_ref"], "Deployment contradicts cited DNS target")
  end
end

def sequence(flow, relationships, nodes)
  path = flow.fetch("path").map { |id| relationships.fetch(id) }
  check(!path.empty?, "Empty flow: #{flow['id']}")
  path.each { |edge| check_link(flow, edge) }
  path.each_cons(2) do |first, second|
    check(first["to"] == second["from"], "Disconnected flow: #{flow['id']}")
  end

  participants = ([path.first["from"]] + path.map { |edge| edge["to"] }).uniq
  aliases = {}
  lines = ["sequenceDiagram", "    title #{flow.fetch('name')}"]
  participants.each_with_index do |id, i|
    aliases[id] = "p#{i + 1}"
    node = nodes.fetch(id)
    lines << "    participant #{aliases[id]} as #{node.fetch('name') { node.fetch('domain') }}"
  end
  path.each do |edge|
    lines << "    #{aliases[edge['from']]}->>#{aliases[edge['to']]}: #{edge.fetch('request')}"
  end
  path.reverse_each do |edge|
    lines << "    #{aliases[edge['to']]}-->>#{aliases[edge['from']]}: #{edge.fetch('response')}"
  end
  diagram = lines.join("\n")
  check_public_text(diagram) if flow["public"]
  diagram
end

inventory_yaml = File.read(File.join(ROOT, "infrastructure.yaml"))
check_public_text(inventory_yaml)
inventory = YAML.safe_load(inventory_yaml).fetch("infrastructure")
check_inventory_links(inventory)
systems = JSON.parse(File.read(File.join(__dir__, "systems.json")))
documents = Dir[File.join(__dir__, "services", "*.json")].sort.map { |file| JSON.parse(File.read(file)) }
browser = { "id" => "actor.browser", "name" => "브라우저", "state" => "as_is", "public" => true }
nodes = index([browser] + systems + documents.flat_map { |doc| [doc.fetch("service")] + doc.fetch("components") })
system_ids = index(systems)
systems.each do |system|
  check_record(system, %w[id name inventory_ref])
  resource = inventory_resource(inventory, system.fetch("inventory_ref"))
  check(resource.key?("type"), "Expected an inventory resource: #{system['id']}")
  check(resource.fetch("state", "as_is") != "to_be" || system["state"] == "to_be",
        "AS-IS system references planned inventory: #{system['id']}")
end

diagrams = {}
documents.each do |doc|
  fields(doc, %w[service components relationships deployments flows evidence])
  service = doc.fetch("service")
  check_record(service, %w[id domain description status evidence])
  sources = doc.fetch("evidence")
  check_evidence(sources, inventory)
  check(%w[responding unavailable unknown].include?(service.fetch("status")), "Invalid service status")
  check_status(service, sources)
  components = index(doc.fetch("components"))
  relationships = index(doc.fetch("relationships"))
  deployments = doc.fetch("deployments")
  flows = index(doc.fetch("flows"))

  ([service] + components.values + relationships.values + deployments).each do |record|
    check_link(record, service)
    refs = record.fetch("evidence")
    check(refs.is_a?(Array) && !refs.empty?, "Missing evidence: #{service['id']}")
    refs.each { |ref| sources.fetch(ref) }
  end
  components.each_value { |component| check_record(component, %w[id name type evidence]) }
  relationships.each_value do |edge|
    check_record(edge, %w[id from to kind evidence], %w[request response])
    %w[from to].each { |key| check_link(edge, nodes.fetch(edge.fetch(key))) }
  end
  deployments.each do |deployment|
    check_record(deployment, %w[component system environment evidence], %w[compose_service])
    component = components.fetch(deployment.fetch("component"))
    system = system_ids.fetch(deployment.fetch("system"))
    check_link(deployment, component)
    check_link(deployment, system)
    check_host(deployment, component, system, inventory, sources)
    next unless deployment.key?("compose_service")
    files = deployment["evidence"].map { |id| sources.fetch(id) }.select do |source|
      source["basis"] == "repository" && !source["ref"].start_with?("https://") &&
        File.basename(source["ref"]) == "compose.yaml"
    end
    found = files.any? do |source|
      compose = YAML.safe_load(File.read(File.join(ROOT, source["ref"])))
      compose.fetch("services").key?(deployment["compose_service"])
    end
    check(found, "Unknown Compose service: #{deployment['compose_service']}")
    bindings = component["evidence"].map { |id| sources.fetch(id) }.select { |source| source.key?("compose_service") }
    unless bindings.empty?
      matches = bindings.any? do |binding|
        binding["compose_service"] == deployment["compose_service"] && files.any? { |file| file["ref"] == binding["ref"] }
      end
      check(matches, "Compose service differs from component evidence: #{component['id']}")
    end
  end
  flows.each_value do |flow|
    check_record(flow, %w[id name path])
    check_link(flow, service)
    diagram = sequence(flow, relationships, nodes)
    diagrams[[service["id"], flow["id"]]] = diagram if flow["public"]
  end
end

check_public_text(JSON.generate([systems, documents]))
unless UNVERIFIED.empty?
  UNVERIFIED.uniq.each { |item| warn "NOT VERIFIED: #{item}" }
  exit 2
end

if ARGV.empty?
  puts "OK: #{documents.size} service(s), #{systems.size} system(s)"
elsif ARGV.length == 2
  puts diagrams.fetch(ARGV) { abort "Unknown public flow: #{ARGV.join(' ')}" }
else
  abort "Usage: ruby architecture.rb [service_id flow_id]"
end
