Locales = Locales or {}

---Translate a locale key. Falls back to en, then to the key name itself.
function L(key, ...)
  local str = (Locales[Config.Locale] or {})[key] or Locales.en[key]
  if not str then return key end
  if select('#', ...) > 0 then return str:format(...) end
  return str
end

---Amount with the configured currency symbol, e.g. 12345 -> "￥12,345".
function Money(amount)
  local s = ('%d'):format(amount):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '')
  return Config.Currency .. s
end
