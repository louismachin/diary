import std/[os, times, strformat, strutils, algorithm, httpclient, json, net, uri, terminal]
when defined(windows):
  from std/winlean import nil
else:
  from std/posix import nil

# ---------------------------------------------------------------------------
# diary - a tiny command-line diary client for the diary:// protocol
#
#   diary                   write an entry for right now (opens $EDITOR)
#   diary yyyy-MM-dd        write an entry dated to a specific day
#   echo "..." | diary      write an entry from stdin, no editor
#   diary sync              retry anything waiting in the outbox
#   diary pending           list entries waiting in the outbox
#   diary path              print where local state is stored
#   diary help              show usage
#
# Every entry is first written to the outbox as a ready-to-send packet, then
# the whole outbox is flushed to the server oldest-first. If the server can't
# be reached the packet just stays there and goes out on the next run, so
# nothing is ever lost and entries always arrive in the order you wrote them.
#
# Server is configured with $DIARY_SERVER, e.g.
#   export DIARY_SERVER=diary://myserver.example.com:1734
# ($DIARY_HOST / $DIARY_PORT override the individual parts.)
# ---------------------------------------------------------------------------

const
  DefaultPort = 1734
  ConnectTimeout = 5_000   # ms
  ReadTimeout = 10_000     # ms
  PacketExt = ".pkt"

type
  Server = object
    host: string
    port: int

  SendResult = enum
    srOk, srUnreachable, srRejected

# --- config -----------------------------------------------------------------

proc getDiaryDir(): string =
  ## Local state directory. Override with $DIARY_DIR, defaults to ~/.diary
  let envDir = getEnv("DIARY_DIR")
  if envDir.len > 0:
    return expandTilde(envDir)
  return getHomeDir() / ".diary"

proc outboxDir(): string = getDiaryDir() / "outbox"
proc rejectedDir(): string = getDiaryDir() / "rejected"
proc draftsDir(): string = getDiaryDir() / "drafts"

const diaryServer {.strdefine.} = ""
  ## Baked in at build time: nim c -d:diaryServer=diary://host:port ...

proc getServer(): Server =
  result = Server(host: "", port: DefaultPort)
  let raw = getEnv("DIARY_SERVER", diaryServer)   # env var still overrides
  let s = raw.strip(chars = Whitespace + {'"', '\''}).replace("﻿", "")
  if s.len > 0:
    let u = parseUri(if "://" in s: s else: "diary://" & s)
    if u.scheme != "diary" or u.hostname.len == 0:
      let source = if existsEnv("DIARY_SERVER"): "$DIARY_SERVER" else: "baked-in .server"
      quit(&"[diary] can't use server {raw.escape} (from {source}); expected diary://host:port", 1)
    result.host = u.hostname
    if u.port.len > 0:
      result.port = parseInt(u.port)
  if existsEnv("DIARY_HOST"):
    result.host = getEnv("DIARY_HOST")
  if existsEnv("DIARY_PORT"):
    result.port = parseInt(getEnv("DIARY_PORT"))

proc getEditor(): string =
  ## Respect $VISUAL / $EDITOR first, then fall back to whatever is installed.
  for v in ["VISUAL", "EDITOR"]:
    let e = getEnv(v)
    if e.len > 0:
      return e
  for candidate in ["nvim", "vim", "nano", "vi"]:
    if findExe(candidate).len > 0:
      return candidate
  return "vi"

# --- entry content ----------------------------------------------------------

proc afterIn(s: string): string =
  ## "☉︎ in 23°27' Scorpio" -> "23°27' Scorpio"
  let i = s.find(" in ")
  result = if i >= 0: s[i + 4 .. ^1].strip else: s.strip

proc getSky(): tuple[solar, lunar: string] =
  ## Today's sun/moon positions from louismachin.com, e.g.
  ##   ("23°27' Scorpio", "4°56' Aquarius")
  ## Either is "" if the API can't be reached. (Needs -d:ssl.)
  const url = "https://louismachin.com/api/thelemic_date.json"
  try:
    var client = newHttpClient(timeout = 3000)
    defer: client.close()
    let data = parseJson(client.getContent(url))
    result.solar = afterIn(data{"sol"}.getStr(""))
    result.lunar = afterIn(data{"luna"}.getStr(""))
  except CatchableError:
    discard

proc composeInEditor(): string =
  ## Opens a fresh draft file in the editor and returns what was written.
  createDir(draftsDir())
  let path = draftsDir() / (now().format("yyyyMMdd'T'HHmmss") & ".txt")
  writeFile(path, "")
  let code = execShellCmd(getEditor() & " " & quoteShell(path))
  if code != 0:
    echo &"[diary] editor exited with code {code}; draft kept at {path}"
    quit(code)
  result = readFile(path)
  removeFile(path)

proc headerValue(v: string): string =
  ## Header values are line-based, so they can't contain newlines.
  v.multiReplace(("\r", " "), ("\n", " "))

proc extractTags(text: string): tuple[tags, body: string] =
  ## If the first non-blank line is "#foo,bar,baz", pull it out:
  ##   ("foo,bar,baz", rest of the entry)
  ## "# Heading" (with a space) is left alone, so markdown headings survive.
  ## Spaces around tags and repeated '#'s ("#foo, #bar") are tidied up.
  let lines = text.replace("\r\n", "\n").split('\n')
  var i = 0
  while i < lines.len and lines[i].strip.len == 0:
    inc i
  if i < lines.len:
    let first = lines[i].strip
    if first.len > 1 and first[0] == '#' and first[1] notin Whitespace:
      var tags: seq[string]
      for t in first[1 .. ^1].split(','):
        let tag = t.strip.strip(trailing = false, chars = {'#'})
        if tag.len > 0 and tag notin tags:
          tags.add tag
      inc i
      while i < lines.len and lines[i].strip.len == 0:
        inc i
      return (tags.join(","), lines[i .. ^1].join("\n"))
  result = ("", text)

proc buildPacket(fields: openArray[(string, string)], body: string): string =
  ## DIARY WRITE / SET KEY=value ... / END / blank line / body.
  ## Empty values are left out.
  var head = @["DIARY WRITE"]
  for (key, value) in fields:
    if value.len > 0:
      head.add "SET " & key & "=" & headerValue(value)
  head.add "END"
  result = head.join("\n") & "\n\n" & body.replace("\r\n", "\n")
  if not result.endsWith("\n"):
    result.add "\n"

# --- outbox -----------------------------------------------------------------

proc enqueue(packet: string): string =
  ## Writes the packet to the outbox (atomically) and returns its path.
  ## Names sort chronologically, which is the order they get sent in.
  createDir(outboxDir())
  let stamp = now().format("yyyyMMdd'T'HHmmss'.'fff")
  var n = 0
  result = outboxDir() / (stamp & PacketExt)
  while fileExists(result):
    inc n
    result = outboxDir() / (&"{stamp}-{n}{PacketExt}")
  let tmp = result & ".tmp"
  writeFile(tmp, packet)
  moveFile(tmp, result)

proc pendingPackets(): seq[string] =
  if not dirExists(outboxDir()):
    return
  for kind, path in walkDir(outboxDir()):
    if kind == pcFile and path.endsWith(PacketExt):
      result.add path
  result.sort()

proc describePacket(packet: string): string =
  ## "2026-01-01 12:03  first line of the body"
  var date, time, firstLine: string
  let parts = packet.split("\n\n", maxsplit = 1)
  for line in parts[0].splitLines:
    if line.startsWith("SET DATE="): date = line[9 .. ^1]
    elif line.startsWith("SET TIME="): time = line[9 .. ^1]
  if parts.len > 1:
    for line in parts[1].splitLines:
      if line.strip.len > 0:
        firstLine = line.strip
        break
  if firstLine.len > 50:
    firstLine = firstLine[0 ..< 47] & "..."
  &"{date} {time}  {firstLine}"

# --- network ----------------------------------------------------------------

proc halfClose(sock: Socket) =
  ## Equivalent of Ruby's socket.close_write: tell the server we're done
  ## writing while keeping the read side open for its response.
  when defined(windows):
    discard winlean.shutdown(sock.getFd(), 1.cint)   # SD_SEND
  else:
    discard posix.shutdown(sock.getFd(), posix.SHUT_WR)

proc isSuccess(response: string): bool =
  ## Adjust this to match whatever your server replies with.
  let r = response.toUpperAscii
  response.len > 0 and not (r.startsWith("ERR") or r.startsWith("FAIL"))

proc sendPacket(srv: Server, packet: string, response: var string): SendResult =
  response = ""
  if srv.host.len == 0:
    return srUnreachable

  var sock: Socket
  try:
    sock = newSocket()
    sock.connect(srv.host, Port(srv.port), timeout = ConnectTimeout)
  except CatchableError:
    if sock != nil: sock.close()
    return srUnreachable
  defer: sock.close()

  try:
    # Server greets first, e.g. "CONNECT_OK DIARY/1.0"
    let greeting = sock.recvLine(timeout = ReadTimeout).strip()
    if greeting.len == 0:
      return srUnreachable
    sock.send(packet)
    sock.halfClose()
    while true:
      let chunk = sock.recv(4096, timeout = ReadTimeout)
      if chunk.len == 0: break
      response.add chunk
    response = response.strip()
  except CatchableError:
    # Timeouts / resets mid-conversation: keep it queued and retry later.
    return srUnreachable

  result = if isSuccess(response): srOk else: srRejected

proc flushOutbox(srv: Server, verbose = true): tuple[sent, left: int] =
  ## Sends queued packets oldest-first. Stops at the first unreachable
  ## attempt so ordering is preserved. Rejected packets are moved aside
  ## to ~/.diary/rejected so they don't block the queue forever.
  for path in pendingPackets():
    let packet = readFile(path)
    var response: string
    case sendPacket(srv, packet, response)
    of srOk:
      removeFile(path)
      inc result.sent
      if verbose:
        echo &"[diary] sent {describePacket(packet)}"
        echo &"        server: {response}"
    of srRejected:
      createDir(rejectedDir())
      let dest = rejectedDir() / extractFilename(path)
      moveFile(path, dest)
      echo &"[diary] server rejected {describePacket(packet)}"
      echo &"        server: {response}"
      echo &"        packet moved to {dest}"
    of srUnreachable:
      break
  result.left = pendingPackets().len

proc reportLeft(srv: Server, left: int) =
  if left == 0: return
  var where: string
  if srv.host.len == 0:
    where = "no server configured (set DIARY_SERVER)"
  else:
    where = &"couldn't reach {srv.host}:{srv.port}"
  let s = if left == 1: "entry" else: "entries"
  echo &"[diary] {where} - {left} {s} waiting in the outbox, will retry next time"

# --- commands ---------------------------------------------------------------

proc writeEntry(srv: Server, date, time: string, includeSky: bool) =
  let fromPipe = not isatty(stdin)
  let raw = if fromPipe: readAll(stdin) else: composeInEditor()
  let (tags, text) = extractTags(raw)
  if text.strip.len == 0:
    echo "[diary] empty entry, nothing saved"
    # still a good moment to flush anything left over
    let (_, left) = flushOutbox(srv)
    reportLeft(srv, left)
    return

  var fields = @{"DATE": date, "TIME": time}
  if includeSky:
    let sky = getSky()
    fields.add(("SOLAR", sky.solar))
    fields.add(("LUNAR", sky.lunar))
  fields.add(("TAGS", tags))   # skipped by buildPacket when empty

  discard enqueue(buildPacket(fields, text))
  let (_, left) = flushOutbox(srv)
  reportLeft(srv, left)

proc listPending() =
  let files = pendingPackets()
  if files.len == 0:
    echo "[diary] outbox is empty"
    return
  for path in files:
    echo describePacket(readFile(path))

proc printHelp() =
  echo """diary - a tiny command-line diary

Usage:
  diary                 write an entry for right now
  diary yyyy-MM-dd      write an entry dated to a specific day
  echo "..." | diary    write an entry from stdin
  diary sync            retry anything waiting in the outbox
  diary pending         list entries waiting in the outbox
  diary path            print where local state is stored
  diary help            show this help

Start an entry with a line like  #foo,bar,baz  to tag it.

Environment:
  DIARY_SERVER   server to send to, e.g. diary://example.com:1734
  DIARY_HOST     override just the host
  DIARY_PORT     override just the port (default: 1734)
  DIARY_DIR      local state: outbox, drafts (default: ~/.diary)

  DIARY_SERVER defaults to the one baked in at build time (from .env).
  EDITOR         editor to launch (default: nvim/vim/nano/vi, whichever exists)"""

when isMainModule:
  createDir(getDiaryDir())
  let srv = getServer()
  let args = commandLineParams()
  let t = now()

  if args.len == 0:
    writeEntry(srv, t.format("yyyy-MM-dd"), t.format("HH:mm"), includeSky = true)
  else:
    case args[0]
    of "sync", "flush", "-s", "--sync":
      if pendingPackets().len == 0:
        echo "[diary] outbox is empty"
      else:
        let (sent, left) = flushOutbox(srv)
        if left == 0: echo &"[diary] all caught up ({sent} sent)"
        reportLeft(srv, left)
    of "pending", "queue", "-p", "--pending":
      listPending()
    of "path":
      echo getDiaryDir()
    of "help", "-h", "--help":
      printHelp()
    else:
      var d: DateTime
      try:
        d = parse(args[0], "yyyy-MM-dd")
      except TimeParseError:
        echo &"[diary] '{args[0]}' isn't a date or command (try `diary help`)"
        quit(1)
      # Backdated entry: sky positions would be today's, so leave them out.
      writeEntry(srv, d.format("yyyy-MM-dd"), t.format("HH:mm"), includeSky = false)