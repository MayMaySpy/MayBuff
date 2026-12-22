-- Small check helper: T.check(ok, what), then T.done() sets the exit code.
local T = { passed = 0, failed = 0 }
local write = io.write -- the tests replace print to read chat lines

function T.check(ok, what)
  if ok then T.passed = T.passed + 1 else T.failed = T.failed + 1 end
  write(ok and "  ok    " or "  FAIL  ", what, "\n")
  return ok
end

function T.done()
  write(("  %d passed, %d failed\n"):format(T.passed, T.failed))
  os.exit(T.failed == 0 and 0 or 1)
end

return T
