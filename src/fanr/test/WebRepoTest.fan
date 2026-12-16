//
// Copyright (c) 2011, Brian Frank and Andy Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//    8 Jul 11  Brian Frank  Creation
//    20 Apr 16  Steve Krytkowski HTTPS Update
//

using concurrent

**
** WebRepoTest
**
class WebRepoTest : Test
{
  internal TestWebRepoAuth auth := TestWebRepoAuth("bob", "123")
  internal Service? wispService
  internal Int httpPort := 1972
  internal Int? httpsPort := null

  internal Repo? pub      // client with no username, password
  internal Repo? badUser  // client with bad username
  internal Repo? badPass  // client with bad password
  internal Repo? good     // client with proper authentication

  PodSpec? webSpec   // set in doVerifyQuery

//////////////////////////////////////////////////////////////////////////
// Setup/Teardown
//////////////////////////////////////////////////////////////////////////

  override Void setup()
  {
    // create pod file repo
    fr := FileRepo(tempDir.uri)
    fr.publish(podFile("web"))
    fr.publish(podFile("wisp"))
    fr.publish(podFile("util")) // no one allowed to query

    // wrap with WebRepoMod
    mod := TestWebRepoMod
    {
      it.repo = fr
      it.auth = this.auth
      it.pingMeta = it.pingMeta.dup.add("extra", "foo")
    }

    // open wisp service on test port
    wispService = WebRepoMain.makeWispService(mod, httpPort, httpsPort)
    wispService->log->level = LogLevel.silent
    wispService.start

    // setup clients
    pub     = Repo.makeForUri(`http://localhost:$httpPort/`)
    good    = Repo.makeForUri(`http://localhost:$httpPort/`, "bob", "123")
    badUser = Repo.makeForUri(`http://localhost:$httpPort/`, "bad", "123")
    badPass = Repo.makeForUri(`http://localhost:$httpPort/`, "bob", "bad")

    // wisp opens its port in the background
    for (i := 0; i < 100; ++i)
    {
      try { pub.ping; break }
      catch (IOErr e) Actor.sleep(10ms)
    }
  }

  override Void teardown()
  {
    wispService?.uninstall
  }

  File podFile(Str podName) { Env.cur.homeDir + `lib/fan/${podName}.pod` }

//////////////////////////////////////////////////////////////////////////
// Main
//////////////////////////////////////////////////////////////////////////

  Void test()
  {
    verifyPing
    verifyFind
    verifyQuery
    verifyRead
    verifyPublish
  }

  Void testBasic()
  {
    // default is to sign requests
    good.ping
    verifyEq(auth.lastBasic.val, null)

    // released clients skip BASIC, and we only use it if it comes first
    auth.algorithms.val = "PASSWORD,BASIC"
    reopen
    good.ping
    verifyEq(auth.lastBasic.val, null)

    // BASIC sends the password on every request
    auth.algorithms.val = "BASIC,SALTED-HMAC-SHA1"
    reopen
    good.ping
    verifyEq(auth.lastBasic.val, "bob:123")
    auth.allowUser.val = true
    verifyAuthErr("Invalid username: bad [401]", badUser) |r| { r.ping }
    verifyAuthErr("Invalid password [401]", badPass) |r| { r.ping }
    verifyAuthErr("Invalid password [401]", badPass) |r| { r.publish(podFile("inet")) }
    verifyAuthRequired |r| { r.query("*") }
    doVerifyPing(good)
    doVerifyFind(good)
    doVerifyQuery(good)
    doVerifyRead(good)
    doVerifyPublish(good, podFile("inet"))

    // password with a colon and unicode
    r := Repo.makeForUri(`http://127.0.0.1:${httpPort}/`, "bob", "a:b \u00e9")
    verifyAuthErr("Invalid password [401]", r) |x| { x.ping }
    verifyEq(auth.lastBasic.val, "bob:a:b \u00e9")
  }

  Void testBasicSecure()
  {
    // never over plain http to another host
    verifyEq(WebRepo(`https://acme.com/fanr/`, "bob", "123").isSecure, true)
    verifyEq(WebRepo(`http://localhost:8080/fanr/`, "bob", "123").isSecure, true)
    verifyEq(WebRepo(`http://127.0.0.1/fanr/`, "bob", "123").isSecure, true)
    verifyEq(WebRepo(`http://acme.com/fanr/`, "bob", "123").isSecure, false)
    verifyEq(WebRepo(`http://localhost.acme.com/fanr/`, "bob", "123").isSecure, false)

    // raise error rather than fallback to the next algorithm
    auth.algorithms.val = "BASIC,SALTED-HMAC-SHA1"
    host := Type.find("inet::IpAddr").method("local").call->numeric
    r := Repo.makeForUri(`http://${host}:${httpPort}/`, "bob", "123")
    verifyErrMsg(Err#, "Must use https for BASIC authentication: http://${host}:${httpPort}/") { r.ping }
    verifyEq(auth.lastBasic.val, null)
  }

  Void testConfigLogin()
  {
    // login in config is used with the repo in config
    verifyConfigLogin(`https://a.com/fanr/`, null, null, "joe", "secret")
    verifyConfigLogin(`https://a.com/fanr`,  null, null, "joe", "secret")
    verifyConfigLogin(`https://a.com/fanr/`, "bob", "123", "bob", "123")

    // but never with another repo
    verifyConfigLogin(`https://b.com/fanr/`, null, null, null, null)
    verifyConfigLogin(`http://a.com/fanr/`,  null, null, null, null)
    verifyConfigLogin(`https://b.com/fanr/`, "bob", null, "bob", null)
  }

  private Void verifyConfigLogin(Uri repo, Str? user, Str? pass, Str? expectedUser, Str? expectedPass)
  {
    cmd := PingCmd { it.repoUri = repo; it.username = user; it.password = pass }
    cmd.initLogin(`https://a.com/fanr/`, "joe", "secret")
    verifyEq(cmd.username, expectedUser)
    verifyEq(cmd.password, expectedPass)
  }

  ** Make new clients, since a client only queries the algorithms once
  private Void reopen()
  {
    uri := `http://localhost:$httpPort/`
    good    = Repo.makeForUri(uri, "bob", "123")
    badUser = Repo.makeForUri(uri, "bad", "123")
    badPass = Repo.makeForUri(uri, "bob", "bad")
  }

//////////////////////////////////////////////////////////////////////////
// Ping
//////////////////////////////////////////////////////////////////////////

  Void verifyPing()
  {
    // bad credentials
    verifyBadCredentials |r| { r.ping }

    // public and login have access to ping
    doVerifyPing(pub)
    doVerifyPing(good)
  }

  Void doVerifyPing(Repo r)
  {
    p := r.ping
    verifyEq(p["fanr.version"], typeof.pod.version.toStr)
    verifyEq(p["fanr.type"], WebRepo#.qname)
    verifyEq(p["extra"], "foo")
    verifyEq(DateTime.fromStr(p["ts"]).date, Date.today)
  }

//////////////////////////////////////////////////////////////////////////
// Find
//////////////////////////////////////////////////////////////////////////

  Void verifyFind()
  {
    // bad credentials
    verifyBadCredentials |r| { r.find("foo", Version("1.0")) }

    // public not allowed
    auth.allowPublic.val = false
    verifyAuthRequired |r| { r.find("foo", Version("1.0")) }

    // public allowed
    auth.allowPublic.val = true
    doVerifyFind(pub)

    // login not allowed
    auth.allowUser.val = auth.allowPublic.val = false
    verifyForbidden |r| { r.find("foo", Version("1.0")) }

    // login allowed
    auth.allowUser.val = true
    doVerifyFind(good)
  }

  Void doVerifyFind(Repo r)
  {
    wisp := Pod.find("wisp")  // allowed
    util := Pod.find("util")  // never allowed

    pod := r.find("wisp", wisp.version)
    verifyEq(pod.name, "wisp")
    verifyEq(pod.version, wisp.version)

    pod = r.find("wisp", null)
    verifyEq(pod.name, "wisp")
    verifyEq(pod.version, wisp.version)

    badVer := Version("28.99.1234")
    verifyEq(r.find("fooBarNotFound", Version("1.0.123"), false), null)
    verifyEq(r.find("wisp", badVer, false), null)
    verifyErr(UnknownPodErr#) { r.find("wisp", badVer) }
    verifyErr(UnknownPodErr#) { r.find("wisp", badVer, true) }

    verifyForbidden |x| { x.find("util", util.version) }
  }

//////////////////////////////////////////////////////////////////////////
// Query
//////////////////////////////////////////////////////////////////////////

  Void verifyQuery()
  {
    // bad credentials
    verifyBadCredentials |r| { r.query("*") }

    // public not allowed
    auth.allowPublic.val = false
    verifyAuthRequired |r| { r.query("*") }

    // public allowed
    auth.allowPublic.val = true
    doVerifyQuery(pub)

    // login not allowed
    auth.allowUser.val = auth.allowPublic.val = false
    verifyForbidden |r| { r.query("*") }

    // login allowed
    auth.allowUser.val = true
    doVerifyQuery(good)
  }

  Void doVerifyQuery(Repo r)
  {
    pods := r.query("*").sort
    verifyEq(pods.size, 2)
    verifyEq(pods[0].name, "web")
    verifyEq(pods[1].name, "wisp")

    webSpec = pods[0]
  }

//////////////////////////////////////////////////////////////////////////
// Read
//////////////////////////////////////////////////////////////////////////

  Void verifyRead()
  {
    // bad credentials
    verifyBadCredentials |r| { r.read(webSpec) }

    // public not allowed
    auth.allowPublic.val = false
    verifyAuthRequired |r| { r.read(webSpec) }

    // public allowed
    auth.allowPublic.val = true
    doVerifyRead(pub)

    // login not allowed
    auth.allowUser.val = auth.allowPublic.val = false
    verifyForbidden |r| { r.read(webSpec) }

    // login allowed
    auth.allowUser.val = true
    doVerifyRead(good)
  }

  Void doVerifyRead(Repo r)
  {
    temp := tempDir + `web-download.pod`
    out := temp.out
    r.read(webSpec).pipe(out)
    out.close

    spec := PodSpec.load(temp)
    verifyEq(spec.name, "web")
    verifyEq(spec.meta["org.name"], "Fantom")
  }

//////////////////////////////////////////////////////////////////////////
// Publish
//////////////////////////////////////////////////////////////////////////

  Void verifyPublish()
  {
    f := podFile("inet")
    // bad credentials
    verifyBadCredentials |r| { r.publish(f) }

    // public not allowed
    auth.allowPublic.val = false
    verifyAuthRequired |r| { r.publish(f) }

    // public allowed
    auth.allowPublic.val = true
    doVerifyPublish(pub, f)

    // login not allowed
    f = podFile("build")
    auth.allowUser.val = auth.allowPublic.val = false
    verifyForbidden |r| { r.publish(f) }

    // login allowed
    auth.allowUser.val = true
    doVerifyPublish(good, f)

    // no one allowed to publish util
    f = podFile("util")
    verifyForbidden |r| { r.publish(f) }

    // verify query that we successfully published two new pods
    pods := good.query("*").sort
    verifyEq(pods.size, 4)
    verifyEq(pods[0].name, "build")
    verifyEq(pods[1].name, "inet")
    verifyEq(pods[2].name, "web")
    verifyEq(pods[3].name, "wisp")
  }

  Void doVerifyPublish(Repo r, File f)
  {
    spec := r.publish(f)
    verifyEq(spec.name, f.basename)
  }

//////////////////////////////////////////////////////////////////////////
// Authentication
//////////////////////////////////////////////////////////////////////////

  ** Test with invalid username and invalid password
  Void verifyBadCredentials (|Repo| f)
  {
    verifyAuthErr("Invalid username: bad [401]", badUser, f)
    verifyAuthErr("Invalid password (invalid signature) [401]", badPass, f)
  }

  ** Test that public (no credentials) reports auth required
  Void verifyAuthRequired(|Repo| f)
  {
    verifyAuthErr("Authentication required [401]", pub, f)
  }

  ** Test that valid login account is forbidden from an operation
  Void verifyForbidden(|Repo| f)
  {
    verifyAuthErr("Not allowed [403]", good, f)
  }

  Void verifyAuthErr(Str msg, Repo r, |Repo| f)
  {
    Err? err := null
    try
      f(r)
    catch (Err e)
      err = e

    if (err == null) fail("No err raised: $msg")
    if (err isnot RemoteErr) err.trace

    verifyEq(err.typeof, RemoteErr#)
    // echo("     $err")
    verifyEq(err.msg, msg)
  }

}

internal const class TestWebRepoAuth : SimpleWebRepoAuth
{
  new make(Str u, Str p) : super(u, p) { this.pass = p }

  const Str pass
  const AtomicRef algorithms := AtomicRef("PASSWORD,SALTED-HMAC-SHA1")
  const AtomicRef lastBasic  := AtomicRef(null) // last "user:pass" sent with Basic

  override Str[] secretAlgorithms() { ((Str)algorithms.val).split(',') }

  override Bool allowQuery(Obj? u, PodSpec? p) { allow(u, p) }
  override Bool allowRead(Obj? u, PodSpec? p) { allow(u, p) }
  override Bool allowPublish(Obj? u, PodSpec? p) { allow(u, p) }

  const AtomicBool allowPublic := AtomicBool(false)
  const AtomicBool allowUser   := AtomicBool(false)

  Bool allow(Obj? u, PodSpec? p)
  {
    if (p?.name == "util") return false // util never allowed
    return allowPublic.val  || (u != null && allowUser.val)
  }
}

** Server which supports HTTP Basic
internal const class TestWebRepoMod : WebRepoMod
{
  new make(|This| f) : super(f) {}

  override Obj? authenticate()
  {
    header := req.headers["Authorization"]
    if (header == null) return super.authenticate

    auth  := (TestWebRepoAuth)this.auth
    login := Buf.fromBase64(header["Basic ".size..-1]).readAllStr
    auth.lastBasic.val = login
    colon := login.index(":")
    name  := login[0..<colon]
    user  := auth.user(name)
    if (user == null) { sendUnauthErr("Invalid username: ${name}"); return null }
    if (login[colon+1..-1] != auth.pass) { sendUnauthErr("Invalid password"); return null }
    return user
  }
}
