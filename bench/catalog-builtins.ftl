# Builtins workload: exercises the function registry (NUMBER), CLDR
# plural selects and isolation-on formatting. The common-subset
# catalog.ftl avoids all three (rhoella#21: ts/py/rs lack them until
# the port lands); THIS catalog is only run against engines that
# carry the builtins — fluent.js and fluent-rs today, the rhoella
# fleet as rhoella#21 lands per runtime. Every engine formats with
# isolation ON here (useIsolating: true) and the same string-typed
# vars, so the sink stays the cross-engine truth check.

n-plain = Round number { NUMBER($n) }
n-float = Rounded to two decimals { NUMBER($p, minimumFractionDigits: 2) }
plural-apples =
    { $n ->
        [one] { $n } apple
       *[other] { $n } apples
    }
plural-with-number =
    { NUMBER($n) ->
        [one] one item ({ $n })
       *[other] many items ({ $n })
    }
fallback-default =
    { $letter ->
        [a] Alpha
       *[other] Letter { $letter }
    }
greeting = Hello, { $name }! Today is { $date }.
iso-value = Position: { $caption }
term-call = { -term-value }
-term-value = The shared value
