# frozen_string_literal: true

module Logifos
  # Ractor-isolation support for the library's process-level state.
  #
  # Ruby Ractors forbid sharing a mutable object through a constant,
  # accessing class variables, and setting a class/module instance
  # variable from a non-main Ractor. Two mechanisms cover the library:
  #
  # - Global read-only content is shared: frozen constants, the loaded
  #   extension, and the values deep-frozen here (typed results, Config,
  #   font payloads) — Ractor-shareable, no copy per Ractor.
  # - Context state is per-Ractor: Ractor.current[] is the Ractor's own
  #   storage, shared by its threads and fibers and invisible to other
  #   Ractors, so every Ractor keeps one default Context and nothing
  #   crosses a Ractor boundary.
  module RactorSupport
    # Key for the per-Ractor bag.
    STORE_KEY = :logifos_ractor_local

    module_function

    # True when running in the main Ractor (also true when the runtime
    # has no Ractor, e.g. older Rubies or non-GVL engines).
    def main_ractor?
      return true unless defined?(::Ractor)
      # Ractor.main? exists only on Ruby 3.4+; older Rubies compare
      # against the main Ractor object.
      return ::Ractor.main? if ::Ractor.respond_to?(:main?)

      ::Ractor.current.equal?(::Ractor.main)
    end

    # Deep-freeze +value+ and mark it shareable for non-main Ractors.
    def shareable_value(value)
      return value unless defined?(::Ractor)

      ::Ractor.make_shareable(value)
    end

    # Make +block+ shareable so a method defined from it can be called
    # from non-main Ractors. Falls back to +block+ when the block itself
    # references unshareable state (or there is no Ractor).
    def shareable_proc(block)
      return block unless defined?(::Ractor)

      ::Ractor.make_shareable(block)
    rescue StandardError
      block
    end

    # Define a method whose defining Proc is shareable.
    def define_shareable_method(target, name, &block)
      target.define_method(name, shareable_proc(block))
    end

    # Deep-freeze +value+ in place and return it: every string, hash and
    # array below it becomes read-only, so the value is Ractor-shareable.
    # The wire data a result is built from is fresh JSON-decoded content,
    # owned by the result, so freezing it in place is safe.
    def deep_freeze(value)
      case value
      when Hash
        value.each do |key, item|
          deep_freeze(key)
          deep_freeze(item)
        end
      when Array
        value.each { |item| deep_freeze(item) }
      end
      value.freeze
    end

    # The per-Ractor key/value store: Ractor-local storage when the engine
    # has Ractor#[] (Ruby 3.2+ CRuby) — shared by the Ractor's threads and
    # fibers, isolated from other Ractors — else Thread.current[].
    def store
      if ractor_local?
        ::Ractor.current[STORE_KEY] ||= {}
      else
        Thread.current[STORE_KEY] ||= {}
      end
    end

    # The value stored under +key+, computing and storing it with the
    # block on first access. The block result must live in this Ractor
    # (no Ractor-shareable requirement on values computed and read
    # there).
    def fetch(key)
      s = store
      return s[key] if s.key?(key)

      s[key] = yield
    end

    # Whether the engine keeps values per Ractor (Ractor.current[]).
    def ractor_local?
      defined?(::Ractor) && ::Ractor.current.respond_to?(:[]) && ::Ractor.current.respond_to?(:[]=)
    end
  end
end
