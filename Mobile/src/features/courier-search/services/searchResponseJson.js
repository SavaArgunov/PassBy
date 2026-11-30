// JSON numbers for decimal(18,2) can exceed JS Number precision. Preserve only
// money and int64 IDs as strings before Number conversion can lose precision.
export function parseSearchResponse(text) {
  const tagged = text.replace(/"(?:\\.|[^"\\])*"|-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?/g, token =>
    token.startsWith('"') ? token : `{"__passbyNumber":${JSON.stringify(token)}}`)
  return JSON.parse(tagged, (key,value) => {
    if (value && typeof value === 'object' && !Array.isArray(value) && Object.keys(value).length === 1 && typeof value.__passbyNumber === 'string') {
      return ['minRewardReceived','maxRewardReceived','delivererIntentId'].includes(key) ? value.__passbyNumber : Number(value.__passbyNumber)
    }
    return value
  })
}
