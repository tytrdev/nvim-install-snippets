local gen = require("install_snippets.luagen")

return function(t)
  t.test("luagen: scalars and escaping", function()
    t.eq('"a\\"b\\\\c\\n"', gen.str('a"b\\c\n'))
    t.eq("3", gen.value(3))
    t.eq("0.5", gen.value(0.5))
    t.eq("true", gen.value(true))
    t.eq("{}", gen.value({}))
  end)

  t.test("luagen: short lists inline, maps multi-line with sorted keys", function()
    t.eq('{ "a", "b" }', gen.value({ "a", "b" }))
    t.eq('{\n  b = 1,\n  ["not-ident"] = { "x" },\n  z = "q",\n}', gen.value({ z = "q", b = 1, ["not-ident"] = { "x" } }))
    t.eq("{\n  [\"end\"] = 1,\n}", gen.value({ ["end"] = 1 }))
  end)

  t.test("luagen: functions are rejected with a path", function()
    t.raises(function()
      gen.value({ a = { b = print } }, 0, "opts")
    end, "opts.a.b: cannot render a function")
  end)

  t.test("luagen: reindent strips common indent", function()
    t.eq({ "    a()", "    if x then", "      b()", "    end" }, gen.reindent("\n  a()\n  if x then\n    b()\n  end\n", 2))
  end)
end
