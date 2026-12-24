# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

# The committed vendor/cldr/ tree is the DEV/TEST fixture (the sealed
# bytes, drift-proof). The installed gem ships CODE only — specs point
# the loader at the fixture explicitly, exactly as the shipped loader
# requires its consumers to.
Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)
# The reference collation reads its own seam (Collation.data_path=);
# point it at the same fixture so the native parity examples compare
# the core against a reference that has data.
Rhoella::Collation.data_path = File.expand_path("../vendor/cldr", __dir__)

# Shared spec support (the Ractor surface probe sweep, used by the
# Ractor specs and by the fresh-process conformance subprocess).
Dir[File.expand_path("support/**/*.rb", __dir__)].sort.each { |file| require file }
