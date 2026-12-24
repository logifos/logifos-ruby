# frozen_string_literal: true

# RubyGems matches an unversioned linux platform (x86_64-linux) against musl
# too, and picks it over -linux-musl on Alpine (parsanol-ruby#710). Name the
# GNU linux platform gems for their libc (x86_64-linux-gnu, aarch64-linux-gnu,
# arm-linux-gnu): the tagged platform still matches glibc RubyGems and no
# longer matches musl, so Alpine resolves the -linux-musl gem.
#
# The package's data.tar.gz is carried byte for byte; only metadata.gz (the
# platform) and checksums.yaml.gz are rewritten, so the rewrite is cheap.
# Prints the gem path to use: the renamed gem for a GNU linux platform, the
# source path unchanged otherwise.

require "digest"
require "fileutils"
require "rubygems/package"
require "rubygems/package/tar_reader"
require "rubygems/package/tar_writer"
require "stringio"
require "yaml"
require "zlib"

GNU_PLATFORMS = %w[x86_64-linux aarch64-linux arm-linux].freeze

def gzip(data)
  io = StringIO.new
  writer = Zlib::GzipWriter.new(io)
  writer.write(data)
  writer.close
  io.string
end

def tag_linux_platform(spec, platform)
  spec.platform = Gem::Platform.new("#{platform}-gnu")
  minimum = Gem::Requirement.new(">= 3.3.22")
  spec.required_rubygems_version =
    if spec.required_rubygems_version == Gem::Requirement.default
      minimum
    else
      Gem::Requirement.new(spec.required_rubygems_version, minimum)
    end
end

source = ARGV.fetch(0)
platform = ARGV.fetch(1)
unless GNU_PLATFORMS.include?(platform)
  puts source
  exit
end

destination = nil
File.open(source, "rb") do |input|
  File.open("#{source}.tmp", "wb") do |output|
    writer = Gem::Package::TarWriter.new(output)
    metadata_gz = nil
    data_sha256 = Digest::SHA256.new
    data_sha512 = Digest::SHA512.new
    Gem::Package::TarReader.new(input).each do |entry|
      case entry.full_name
      when "metadata.gz"
        spec = Gem::Specification.from_yaml(Zlib::GzipReader.new(StringIO.new(entry.read)).read)
        tag_linux_platform(spec, platform)
        metadata_gz = gzip(spec.to_yaml)
        destination = File.join(File.dirname(File.expand_path(source)), spec.file_name)
        writer.add_file_simple("metadata.gz", 0o444, metadata_gz.bytesize) { |file| file.write(metadata_gz) }
      when "data.tar.gz"
        writer.add_file_simple("data.tar.gz", 0o444, entry.header.size) do |file|
          while (chunk = entry.read(65_536))
            data_sha256.update(chunk)
            data_sha512.update(chunk)
            file.write(chunk)
          end
        end
      end
    end
    checksums = {
      "SHA256" => {
        "metadata.gz" => Digest::SHA256.hexdigest(metadata_gz),
        "data.tar.gz" => data_sha256.hexdigest
      },
      "SHA512" => {
        "metadata.gz" => Digest::SHA512.hexdigest(metadata_gz),
        "data.tar.gz" => data_sha512.hexdigest
      }
    }
    checksums_gz = gzip(YAML.dump(checksums))
    writer.add_file_simple("checksums.yaml.gz", 0o444, checksums_gz.bytesize) { |file| file.write(checksums_gz) }
    writer.close
  end
end

FileUtils.mv("#{source}.tmp", destination)
FileUtils.rm_f(source)
puts destination
