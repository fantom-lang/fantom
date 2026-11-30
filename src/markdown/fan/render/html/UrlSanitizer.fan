//
// Copyright (c) 2024, Brian Frank and Andy Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   23 Oct 2024  Matthew Giannini  Creation
//

**
** Sanitizes uris for img and a elements by whitelisting protocols.
** This is intended to prevent XSS payloads like
**
**      [Click this totally safe url](javascript:document.xss=true;)
**
@Js
const mixin UrlSanitizer
{
  ** Sanitize a url for use in the href attribute of a Link
  abstract Str sanitizeLink(Str url)

  ** Sanitize a url for use in the src attribute of a Image
  virtual Str sanitizeImage(Str url) { sanitizeLink(url) }
}

**************************************************************************
** DefaultUrlSanitizer
**************************************************************************

**
** Allows http, https, and mailto protocols for url, plus data urls for
** png, gif, jpeg, and webp images (the same data rule as cmark,
** commonmark.js, and markdown-it). Also allows protocol relative urls,
** and relative urls.
**
** The url is first normalized the way browsers do before they parse it
** (WHATWG URL spec): leading and trailing C0 controls and spaces are
** stripped and every tab and newline is removed.
**
@Js
internal const class DefaultUrlSanitizer : UrlSanitizer
{
  new make_default() : this.make(["http", "https", "mailto"]) { }

  new make(Str[] protocols)
  {
    this.protocols = protocols
  }

  const Str[] protocols

  ** Data url prefixes that are always allowed
  static const Str[] safeData := ["data:image/png", "data:image/gif", "data:image/jpeg", "data:image/webp"]

  override Str sanitizeLink(Str url)
  {
    url = normalize(url)
    for (i := 0; i < url.size; ++i)
    {
      c := url[i]
      if (c == '/' || c == '?' || c == '#') break
      if (c == ':')
      {
        scheme := url[0..<i].lower
        if (protocols.contains(scheme)) return url
        if (scheme == "data" && safeData.any |p| { url.lower.startsWith(p) }) return url
        return ""
      }
    }
    return url
  }

  ** Strip leading and trailing C0 controls and spaces, and remove every
  ** tab and newline. Written out instead of using Str.trim so JS matches
  ** the JVM.
  private static Str normalize(Str url)
  {
    s := 0
    e := url.size
    while (s < e && url[s] <= ' ') ++s
    while (e > s && url[e-1] <= ' ') --e
    buf := StrBuf(e - s)
    for (i := s; i < e; ++i)
    {
      c := url[i]
      if (c != '\t' && c != '\n' && c != '\r') buf.addChar(c)
    }
    return buf.toStr
  }
}
