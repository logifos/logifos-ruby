# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require "logifos"

RSpec.describe Logifos::NativeRuntime, ".bundled_library_path" do
  let(:lib) { Dir.mktmpdir("logifos-lib-") }
  let(:vendored_name) { RbConfig::CONFIG.fetch("host_os").include?("darwin") ? "liblogifos.dylib" : "liblogifos.so" }
  let(:external) { File.join(lib, "external", "liblogifos.so") }

  around do |example|
    previous = ENV.fetch("LOGIFOS_FFI_LIB", nil)
    ENV["LOGIFOS_FFI_LIB"] = external if example.metadata[:ffi_lib]
    example.run
    ENV["LOGIFOS_FFI_LIB"] = previous
  end

  after { FileUtils.remove_entry(lib) }

  def touch(path)
    FileUtils.mkdir_p(File.dirname(path))
    FileUtils.touch(path)
    path
  end

  def vendored
    touch(File.join(lib, "logifos", "native", vendored_name))
  end

  it "finds the gem-vendored cdylib where the cross-gem build puts it" do
    expected = vendored
    expect(described_class.bundled_library_path(lib: lib)).to eq(expected)
  end

  it "lets LOGIFOS_FFI_LIB name the engine first", :ffi_lib do
    touch(external)
    vendored
    expect(described_class.bundled_library_path(lib: lib)).to eq(external)
  end

  it "refuses typed when no engine ships" do
    expect { described_class.bundled_library_path(lib: lib) }
      .to raise_error(Logifos::LibraryError, /no bundled engine/)
  end
end
