# frozen_string_literal: true

require "open3"
require "rbconfig"

# Each file of the library names its own load-time dependencies: the suite
# always has the whole library loaded, which hides a missing require until a
# consumer loads the file on its own (parsanol-ruby#730).
RSpec.describe "the library files require on their own" do
  def cold_require(feature)
    lib = File.expand_path("../../lib", __dir__)
    Open3.capture3(RbConfig.ruby, "-I", lib, "-e", "require #{feature.inspect}")
  end

  %w[logifos logifos/batch logifos/config logifos/context logifos/errors logifos/native
     logifos/native_library logifos/native_runtime logifos/png logifos/ractor_support
     logifos/response logifos/results logifos/version].each do |feature|
    it "loads #{feature} in a cold process" do
      _, stderr, status = cold_require(feature)

      expect(status.success?).to be(true), stderr
    end
  end
end
