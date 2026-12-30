import std/[ algorithm, base64, json, os, osproc, parseopt, sets, streams, strformat, strtabs, strutils, tables, times ]

type
  Config = object
    days: int
    width: int
    min_pct: float
    top_count: int
    max_also: int
    author_match: seq[string]
    exclude_orgs: HashSet[string]
    exclude_repos: HashSet[string]
    exclude_langs: HashSet[string]
    icons_dir: string
    out_dir: string
    widget_out: string
    app_tokens_file: string
    from_json: string
    show_name: bool

  RepoTarget = object
    full_name: string
    created_at: string
    pushed_at: string
    token: string

  LangMeta = object
    color: string
    icon_file: string

  LangRow = object
    lang: string
    loc: int
    pct: float

  AlsoPlacement = object
    row: LangRow
    x: float
    line_idx: int
    item_w: float

const
  SKIP_SUBSTRS = [
    "node_modules/", "vendor/", "dist/", "build/", "archive/",
    "playermodule/", ".min.", ".bundle.", ".archive.",
    "pnpm-lock", "package-lock", "yarn.lock", "composer.lock",
    "worker-configuration.d.ts", ".d.ts",
  ]

  BOT_SUBSTRS = [
    "[bot]", "dependabot", "renovate", "github-actions",
  ]

  EXT_TO_LANG = {
    ".php": "PHP",
    ".ts": "TypeScript", ".tsx": "TypeScript", ".mts": "TypeScript", ".cts": "TypeScript",
    ".js": "TypeScript", ".jsx": "TypeScript", ".mjs": "TypeScript", ".cjs": "TypeScript",
    ".vue": "Vue",
    ".astro": "Astro",
    ".svelte": "Svelte",
    ".py": "Python",
    ".luau": "Luau",
    ".lua": "Lua",
    ".blood": "Blood",
    ".go": "Go",
    ".swift": "Swift",
    ".kk": "Koka",
    ".c": "C", ".h": "C",
    ".cpp": "C++", ".hpp": "C++", ".cc": "C++", ".cxx": "C++",
    ".cs": "C#",
    ".rs": "Rust",
    ".zig": "Zig",
    ".nim": "Nim",
    ".gleam": "Gleam",
    ".odin": "Odin",
    ".roc": "Roc",
    ".ua": "Uiua",
    ".ex": "Elixir", ".exs": "Elixir",
    ".java": "Java",
    ".s": "Assembly",
    ".css": "CSS", ".scss": "SCSS", ".less": "Less",
    ".sh": "Shell", ".bash": "Shell",
    ".sql": "SQL",
    ".html": "HTML",
  }.toTable

  LANG_STYLES = {
    "PHP":        LangMeta(color: "#9B5DE5", icon_file: "php.svg"),
    "TypeScript": LangMeta(color: "#3178C6", icon_file: "typescript.svg"),
    "Luau":       LangMeta(color: "#00A2FF", icon_file: "luau.svg"),
    "Lua":        LangMeta(color: "#000080", icon_file: "lua.svg"),
    "Blood":      LangMeta(color: "#DC1F3A", icon_file: "blood.svg"),
    "Astro":      LangMeta(color: "#FF5D01", icon_file: "astro.svg"),
    "JavaScript": LangMeta(color: "#EAB308", icon_file: "javascript.svg"),
    "Python":     LangMeta(color: "#3776AB", icon_file: "python.svg"),
    "CSS":        LangMeta(color: "#00AEFF", icon_file: "css.svg"),
    "SCSS":       LangMeta(color: "#CD6799", icon_file: "scss.svg"),
    "Less":       LangMeta(color: "#1D365D", icon_file: "less.svg"),
    "Vue":        LangMeta(color: "#41B883", icon_file: "vue.svg"),
    "C":          LangMeta(color: "#2B6CB0", icon_file: "c.svg"),
    "C++":        LangMeta(color: "#F34B7D", icon_file: "cpp.svg"),
    "C#":         LangMeta(color: "#178600", icon_file: "csharp.svg"),
    "Shell":      LangMeta(color: "#4EAA25", icon_file: "shell.svg"),
    "Swift":      LangMeta(color: "#EF5035", icon_file: "swift.svg"),
    "Svelte":     LangMeta(color: "#FF3E00", icon_file: "svelte.svg"),
    "Go":         LangMeta(color: "#00ADD8", icon_file: "go.svg"),
    "Koka":       LangMeta(color: "#A855F7", icon_file: "koka.svg"),
    "Rust":       LangMeta(color: "#DEA584", icon_file: "rust.svg"),
    "Zig":        LangMeta(color: "#EC915C", icon_file: "zig.svg"),
    "Nim":        LangMeta(color: "#FFC200", icon_file: "nim.svg"),
    "Gleam":      LangMeta(color: "#FFAFF3", icon_file: "gleam.svg"),
    "Odin":       LangMeta(color: "#60AFFE", icon_file: "odin.svg"),
    "Assembly":   LangMeta(color: "#B07D3C", icon_file: "assembly.svg"),
    "SQL":        LangMeta(color: "#E38C00", icon_file: "sql.svg"),
    "HTML":       LangMeta(color: "#E34C26", icon_file: "html.svg"),
    "Java":       LangMeta(color: "#B07219", icon_file: "java.svg"),
  }.toTable

proc escape_xml(s: string): string =
  result = newStringOfCap(s.len)
  for ch in s:
    case ch
    of '&': result.add("&amp;")
    of '<': result.add("&lt;")
    of '>': result.add("&gt;")
    of '"': result.add("&quot;")
    else: result.add(ch)

proc parse_csv_lower(raw: string): seq[string] =
  for part in raw.split(','):
    let s = part.strip().toLowerAscii()
    if s.len > 0:
      result.add(s)

proc parse_config(): Config =
  result = Config(
    days: 30,
    width: 680,
    min_pct: 0.9,
    top_count: 5,
    max_also: 10,
    author_match: parse_csv_lower(getEnv("AUTHOR_MATCH", "")),
    icons_dir: getEnv("ICONS_DIR", "icons"),
    out_dir: getEnv("OUT_DIR", "assets"),
    widget_out: getEnv("WIDGET_OUT", ""),
    app_tokens_file: getEnv("APP_TOKENS_FILE", ""),
    from_json: "",
    show_name: true,
  )
  for org in parse_csv_lower(getEnv("EXCLUDE_ORGS", "")):
    result.exclude_orgs.incl(org)
  for repo in parse_csv_lower(getEnv("EXCLUDE_REPOS", "")):
    result.exclude_repos.incl(repo)
  let default_exclude_langs =
    if existsEnv("EXCLUDE_LANGS"): getEnv("EXCLUDE_LANGS")
    else: "css,scss,less,html,sql"
  for lang in parse_csv_lower(default_exclude_langs):
    result.exclude_langs.incl(lang)

  var p = initOptParser(commandLineParams())
  while true:
    p.next()
    case p.kind
    of cmdEnd: break
    of cmdShortOption, cmdLongOption:
      case p.key.toLowerAscii()
      of "days": result.days = parseInt(p.val)
      of "width": result.width = parseInt(p.val)
      of "min-pct", "min_pct": result.min_pct = parseFloat(p.val)
      of "top": result.top_count = parseInt(p.val)
      of "max-also", "max_also": result.max_also = parseInt(p.val)
      of "author": result.author_match = parse_csv_lower(p.val)
      of "icons-dir", "icons_dir": result.icons_dir = p.val
      of "out-dir", "out_dir": result.out_dir = p.val
      of "widget-out", "widget_out": result.widget_out = p.val
      of "app-tokens-file", "app_tokens_file": result.app_tokens_file = p.val
      of "from-json", "from_json": result.from_json = p.val
      of "exclude-orgs", "exclude_orgs":
        for org in parse_csv_lower(p.val): result.exclude_orgs.incl(org)
      of "exclude-repos", "exclude_repos":
        for repo in parse_csv_lower(p.val): result.exclude_repos.incl(repo)
      of "exclude-langs", "exclude_langs":
        result.exclude_langs.clear()
        for lang in parse_csv_lower(p.val): result.exclude_langs.incl(lang)
      of "no-name", "no_name": result.show_name = false
      of "help", "h":
        echo """langbars

opts:
  --days=30                      lookback window in days (default: 30)
  --width=680                    SVG width in px (default: 680)
  --top=5                        number of full hero bars (default: 5)
  --max-also=10                  max languages in compact footer row (default: 10)
  --min-pct=0.9                  minimum language share % to include (default: 0.9)
  --author=wlft,wolfite          comma-separated author name/email substrings to include
  --icons-dir=icons              directory containing <lang>.svg files
  --out-dir=dist                 output directory for langs_30d_{dark,light}.svg
  --app-tokens-file=PATH         JSON file mapping owner -> GitHub App installation token
  --from-json=PATH               render from precomputed {"added": {...}} JSON (skip git)
  --exclude-langs=css,scss,...   comma-separated languages to omit (default: css,scss,less,html,sql)
  --exclude-orgs=a,b             comma-separated orgs to skip
  --exclude-repos=o/r,...        comma-separated repos to skip
  --no-name                      omit right-aligned language name inside hero bars
"""
        quit(0)
      else: discard
    of cmdArgument: discard

proc curl_get_json(url, token: string): JsonNode =
  let cfg_body =
    "header = \"Authorization: Bearer " & token & "\"\n" &
    "header = \"Accept: application/vnd.github+json\"\n" &
    "header = \"X-GitHub-Api-Version: 2022-11-28\"\n" &
    "header = \"User-Agent: langbars-nim\"\n"
  
  let p = startProcess(
    "curl",
    args = @["-fsSL", "-K", "-", url],
    options = {poUsePath, poStdErrToStdOut},
  )

  p.inputStream.write(cfg_body)
  p.inputStream.close()

  let body = p.outputStream.readAll()
  let rc = p.waitForExit()

  p.close()

  if rc != 0:
    raise newException(IOError, "curl failed for " & url & ": " & body.strip())

  parseJson(body)

proc resolve_fallback_token(): string =
  result = getEnv("GH_TOKEN", getEnv("GITHUB_TOKEN", "")).strip()

  if result.len > 0:
    return
  let (outp, rc) = execCmdEx("gh auth token")

  if rc == 0:
    return outp.strip()

  raise newException(ValueError, "No token found: set APP_TOKENS_FILE, GH_TOKEN, or login with `gh auth login`.")

proc should_include_repo(cfg: Config, full_name: string, is_fork: bool, pushed_at, since_iso: string): bool =
  if is_fork: return false
  if pushed_at < since_iso: return false

  let low = full_name.toLowerAscii()
  if low in cfg.exclude_repos: return false
  let slash = low.find('/')

  if slash > 0 and low[0 ..< slash] in cfg.exclude_orgs:
    return false
  true

proc list_recent_repos(cfg: Config, since_iso: string): seq[RepoTarget] =
  var seen = initHashSet[string]()

  if cfg.app_tokens_file.len > 0 and fileExists(cfg.app_tokens_file):
    # multi-org: {"owner": "ghs_..."}

    let tok_map = parseJson(readFile(cfg.app_tokens_file))

    for _, tok_node in tok_map.pairs:
      let tok = tok_node.getStr()
      var page = 1

      while true:
        let url = &"https://api.github.com/installation/repositories?per_page=100&page={page}"
        let data = curl_get_json(url, tok)
        let repos = data["repositories"]

        if repos.len == 0: break
        for r in repos:
          let fn = r["full_name"].getStr()
          let is_fork = r.getOrDefault("fork").getBool(false)
          let pushed_at = r.getOrDefault("pushed_at").getStr("")
          let created_at = r.getOrDefault("created_at").getStr("")

          if fn notin seen and should_include_repo(cfg, fn, is_fork, pushed_at, since_iso):
            seen.incl(fn)
            result.add(RepoTarget(full_name: fn, created_at: created_at, pushed_at: pushed_at, token: tok))
        if repos.len < 100: break
        inc page
  else:
    # single-token mode

    let tok = resolve_fallback_token()
    var page = 1

    while true:
      let url = &"https://api.github.com/user/repos?affiliation=owner,collaborator,organization_member&sort=pushed&per_page=100&page={page}"
      let repos = curl_get_json(url, tok)

      if repos.kind != JArray or repos.len == 0: break
      var any_recent = false

      for r in repos:
        let fn = r["full_name"].getStr()
        let is_fork = r.getOrDefault("fork").getBool(false)
        let pushed_at = r.getOrDefault("pushed_at").getStr("")
        let created_at = r.getOrDefault("created_at").getStr("")

        if pushed_at >= since_iso:
          any_recent = true

        if fn notin seen and should_include_repo(cfg, fn, is_fork, pushed_at, since_iso):
          seen.incl(fn)
          result.add(RepoTarget(full_name: fn, created_at: created_at, pushed_at: pushed_at, token: tok))

      if repos.len < 100 or not any_recent: break
      inc page

proc git_env_with_token(token: string): StringTableRef =
  result = newStringTable(modeCaseSensitive)

  for k, v in envPairs():
    result[k] = v

  let auth_b64 = encode("x-access-token:" & token)
  result["GIT_TERMINAL_PROMPT"] = "0"
  result["GIT_CONFIG_COUNT"] = "1"
  result["GIT_CONFIG_KEY_0"] = "http.https://github.com/.extraheader"
  result["GIT_CONFIG_VALUE_0"] = "AUTHORIZATION: basic " & auth_b64

proc run_git(args: seq[string], env: StringTableRef): tuple[output: string, rc: int] =
  let p = startProcess("git", args = args, env = env, options = {poUsePath, poStdErrToStdOut})
  let outp = p.outputStream.readAll()
  let rc = p.waitForExit()

  p.close()
  (outp, rc)

proc run_git_stdin(args: seq[string], env: StringTableRef, stdin_data: string): tuple[output: string, rc: int] =
  let p = startProcess("git", args = args, env = env, options = {poUsePath})
  if stdin_data.len > 0:
    p.inputStream.write(stdin_data)
  p.inputStream.close()
  let outp = p.outputStream.readAll()
  let rc = p.waitForExit()

  p.close()
  (outp, rc)

proc resolve_numstat_path(raw: string): string =
  if "=>" notin raw:
    return raw

  let lbrace = raw.find('{')
  let rbrace = if lbrace >= 0: raw.find('}', lbrace) else: -1
  if lbrace >= 0 and rbrace > lbrace:
    let prefix = raw[0 ..< lbrace]
    let inner = raw[lbrace + 1 ..< rbrace]
    let suffix = raw[rbrace + 1 .. ^1]
    let arrow = inner.find("=>")
    if arrow >= 0:
      let new_part = inner[arrow + 2 .. ^1].strip()
      result = (prefix & new_part & suffix).replace("//", "/")
      if result.startsWith("/"):
        result = result[1 .. ^1]
      return result

  raw.split("=>")[^1].replace("}", "").strip()

proc find_linguist_excluded(dir: string, env: StringTableRef, paths: seq[string]): HashSet[string] =
  result = initHashSet[string]()
  if paths.len == 0:
    return

  const CHUNK_SIZE = 200
  var start_idx = 0
  while start_idx < paths.len:
    let stop_idx = min(start_idx + CHUNK_SIZE, paths.len)
    var payload = ""
    for i in start_idx ..< stop_idx:
      payload.add(paths[i])
      payload.add('\0')

    let (outp, rc) = run_git_stdin(@[
      "-C", dir, "check-attr",
      "--source=HEAD",
      "--stdin", "-z",
      "linguist-generated",
      "linguist-vendored",
      "linguist-documentation",
    ], env, payload)

    if rc == 0 and outp.len > 0:
      let parts = outp.split('\0')
      var i = 0
      while i + 2 < parts.len:
        let p = parts[i]
        let val = parts[i + 2].toLowerAscii()
        if val == "set" or val == "true":
          result.incl(p)
        i += 3

    start_idx = stop_idx

proc scan_repo_loc(cfg: Config, repo: RepoTarget, tmp_base, since_iso, shallow_date: string): Table[string, int] =
  result = initTable[string, int]()
  let dir = tmp_base / repo.full_name.replace("/", "__")
  let env = git_env_with_token(repo.token)
  let url = "https://github.com/" & repo.full_name & ".git"

  var (_, rc) = run_git(@["clone", "--no-checkout", "--quiet", "--shallow-since=" & shallow_date, url, dir], env)
  if rc != 0:
    removeDir(dir)
    (_, rc) = run_git(@["clone", "--no-checkout", "--quiet", url, dir], env)
    if rc != 0:
      stderr.writeLine("warn: failed to clone " & repo.full_name)
      return

  let shallow_path = dir / ".git" / "shallow"
  let is_old_repo = repo.created_at.len > 0 and repo.created_at < since_iso
  if is_old_repo and fileExists(shallow_path):
    discard run_git(@["-C", dir, "fetch", "--deepen=2", "--quiet"], env)

  var shallow_shas = initHashSet[string]()
  if fileExists(shallow_path):
    for line in readFile(shallow_path).splitLines():
      let s = line.strip()
      if s.len > 0: shallow_shas.incl(s)

  let (log_out, log_rc) = run_git(@[
    "-C", dir,
    "-c", "core.quotepath=false",
    "log",
    "--since=" & since_iso,
    "--no-merges",
    "--numstat",
    "--format=COMMIT:%H|%an|%ae",
  ], env)
  if log_rc != 0:
    return

  var entries: seq[tuple[path: string, lang: string, added: int]] = @[]
  var seen_paths = initHashSet[string]()
  var unique_paths: seq[string] = @[]

  var keep = false
  for line in log_out.splitLines():
    if line.startsWith("COMMIT:"):
      let body = line[7 .. ^1]
      let parts = body.split('|')
      let sha = if parts.len > 0: parts[0] else: ""
      let low = body.toLowerAscii()
      var is_bot = false
      for bot in BOT_SUBSTRS:
        if bot in low:
          is_bot = true
          break
      let is_bad_boundary = is_old_repo and (sha in shallow_shas)
      var author_ok = true
      if cfg.author_match.len > 0:
        author_ok = false
        for pat in cfg.author_match:
          if pat in low:
            author_ok = true
            break
      keep = (not is_bot) and (not is_bad_boundary) and author_ok
      continue

    if not keep or '\t' notin line:
      continue
    let cols = line.split('\t')
    if cols.len < 3: continue
    if cols[0] == "-" or cols[1] == "-": continue
    let path = resolve_numstat_path(cols[2])
    let path_low = path.toLowerAscii()
    var skip = false
    for sub in SKIP_SUBSTRS:
      if sub in path_low:
        skip = true
        break
    if skip: continue

    let (_, _, ext) = splitFile(path)
    let ext_low = ext.toLowerAscii()
    if ext_low in EXT_TO_LANG:
      let lang = EXT_TO_LANG[ext_low]
      try:
        let added = parseInt(cols[0])
        if added > 0:
          entries.add((path: path, lang: lang, added: added))
          if path notin seen_paths:
            seen_paths.incl(path)
            unique_paths.add(path)
      except ValueError:
        discard

  let excluded = find_linguist_excluded(dir, env, unique_paths)
  for entry in entries:
    if entry.path notin excluded:
      result[entry.lang] = result.getOrDefault(entry.lang) + entry.added

proc extract_attr(tag, attr_name: string): string =
  let needle = attr_name & "=\""
  let pos = tag.find(needle)
  if pos < 0: return ""
  let start = pos + needle.len
  let stop = tag.find('"', start)
  if stop < 0: return ""
  tag[start ..< stop]

proc namespace_svg_ids(svg_body, prefix: string): string =
  var ids = initHashSet[string]()
  var idx = 0
  while true:
    let pos = svg_body.find("id=\"", idx)
    if pos < 0: break
    let start = pos + 4
    let stop = svg_body.find('"', start)
    if stop < 0: break
    ids.incl(svg_body[start ..< stop])
    idx = stop + 1

  result = svg_body
  for old_id in ids:
    let new_id = prefix & old_id
    result = result.replace("id=\"" & old_id & "\"", "id=\"" & new_id & "\"")
    result = result.replace("url(#" & old_id & ")", "url(#" & new_id & ")")
    result = result.replace("href=\"#" & old_id & "\"", "href=\"#" & new_id & "\"")

proc load_icon(icons_dir, lang: string, idx: int, theme: string): tuple[vb: string, inner: string] =
  let meta = LANG_STYLES.getOrDefault(lang, LangMeta(color: "#64748B", icon_file: ""))
  if meta.icon_file.len > 0:
    let path = icons_dir / meta.icon_file
    if fileExists(path):
      let raw = readFile(path).strip()
      let open_start = raw.find("<svg")
      if open_start >= 0:
        let open_end = raw.find('>', open_start)
        let close_start = raw.rfind("</svg>")
        if open_end > open_start and close_start > open_end:
          let open_tag = raw[open_start .. open_end]
          var vb = extract_attr(open_tag, "viewBox")
          if vb.len == 0: vb = "0 0 512 512"
          let inner_raw = raw[open_end + 1 ..< close_start].strip()
          let inner = namespace_svg_ids(inner_raw, &"{theme}_ic{idx}_")
          return (vb, inner)
  ("0 0 24 24", &"<circle cx=\"12\" cy=\"12\" r=\"9\" fill=\"{meta.color}\"/>")

proc fmt_pct(p: float): string =
  &"{p:.1f}%"

proc render_svg(cfg: Config, hero_rows, also_rows: seq[LangRow], theme: string): string =
  let pad_x = 4
  let pad_y = 6
  let icon_size = 26
  let icon_gap = 14
  let bar_h = 34
  let row_gap = 10
  let row_step = bar_h + row_gap
  let bar_x = pad_x + icon_size + icon_gap
  let bar_w = cfg.width - bar_x - pad_x

  let track_opacity = if theme == "dark": "0.34" else: "0.22"
  let dark_text = "#111827"
  let name_fill = if theme == "dark": "#FFFFFF" else: dark_text
  let name_opacity = if theme == "dark": "0.78" else: "0.72"
  let also_name_fill = if theme == "dark": "#E5E7EB" else: "#374151"
  let also_pct_fill = if theme == "dark": "#9CA3AF" else: "#6B7280"

  let also_icon = 14
  let also_row_h = 24
  let also_start_x = bar_x
  let also_max_x = cfg.width - pad_x

  var also_placements: seq[AlsoPlacement] = @[]
  var also_lines = 0
  if also_rows.len > 0:
    also_lines = 1
    var cur_x = float(also_start_x)
    var line_idx = 0
    for r in also_rows:
      let pct_str = fmt_pct(r.pct)
      let text_w = float(r.lang.len) * 7.2 + 5.0 + float(pct_str.len) * 6.8
      let item_w = float(also_icon) + 6.0 + text_w
      if cur_x > float(also_start_x) and (cur_x + item_w) > float(also_max_x):
        inc line_idx
        also_lines = line_idx + 1
        cur_x = float(also_start_x)
      also_placements.add(AlsoPlacement(row: r, x: cur_x, line_idx: line_idx, item_w: item_w))
      cur_x += item_w + 16.0

  let hero_block_h = hero_rows.len * bar_h + max(0, hero_rows.len - 1) * row_gap
  let also_top_gap = if also_lines > 0: 14 else: 0
  let also_block_h = if also_lines > 0: also_lines * also_row_h else: 0
  let height = pad_y * 2 + hero_block_h + also_top_gap + also_block_h

  var parts: seq[string] = @[
    &"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"{cfg.width}\" height=\"{height}\" viewBox=\"0 0 {cfg.width} {height}\" fill=\"none\" role=\"img\" aria-label=\"Last {cfg.days} days language distribution\">",
    "<style>",
    "  .pct { font-family: -apple-system, BlinkMacSystemFont, \"Segoe UI\", Inter, Helvetica, Arial, sans-serif; font-size: 16px; font-weight: 600; font-variant-numeric: tabular-nums; }",
    "  .name { font-family: -apple-system, BlinkMacSystemFont, \"Segoe UI\", Inter, Helvetica, Arial, sans-serif; font-size: 13px; font-weight: 500; }",
    "  .also-name { font-family: -apple-system, BlinkMacSystemFont, \"Segoe UI\", Inter, Helvetica, Arial, sans-serif; font-size: 12.5px; font-weight: 500; }",
    "  .also-pct { font-family: -apple-system, BlinkMacSystemFont, \"Segoe UI\", Inter, Helvetica, Arial, sans-serif; font-size: 12px; font-weight: 500; font-variant-numeric: tabular-nums; }",
    "</style>",
  ]

  for i, r in hero_rows:
    let y = pad_y + i * row_step
    let color = LANG_STYLES.getOrDefault(r.lang, LangMeta(color: "#64748B", icon_file: "")).color
    let (vb, inner) = load_icon(cfg.icons_dir, r.lang, i, theme)
    let fill_w = max(3.0, (r.pct / 100.0) * float(bar_w))
    let icon_y = float(y) + float(bar_h - icon_size) / 2.0
    let pct_y = float(y) + float(bar_h) / 2.0 + 5.5
    let name_y = float(y) + float(bar_h) / 2.0 + 4.5
    let pct_str = fmt_pct(r.pct)
    let safe_lang = escape_xml(r.lang)

    parts.add("  <g>")
    parts.add(&"    <title>{safe_lang}: {pct_str}</title>")
    parts.add(&"    <svg x=\"{pad_x}\" y=\"{icon_y:.1f}\" width=\"{icon_size}\" height=\"{icon_size}\" viewBox=\"{vb}\" preserveAspectRatio=\"xMidYMid meet\">{inner}</svg>")
    parts.add(&"    <rect x=\"{bar_x}\" y=\"{y}\" width=\"{bar_w}\" height=\"{bar_h}\" fill=\"{color}\" fill-opacity=\"{track_opacity}\"/>")
    parts.add(&"    <rect x=\"{bar_x}\" y=\"{y}\" width=\"{fill_w:.1f}\" height=\"{bar_h}\" fill=\"{color}\"/>")

    if theme == "dark":
      parts.add(&"    <text x=\"{bar_x + 11}\" y=\"{pct_y:.1f}\" fill=\"#FFFFFF\" class=\"pct\">{pct_str}</text>")
    else:
      let clip_id = &"{theme}_clip_{i}"
      parts.add(&"    <defs><clipPath id=\"{clip_id}\"><rect x=\"{bar_x}\" y=\"{y}\" width=\"{fill_w:.1f}\" height=\"{bar_h}\"/></clipPath></defs>")
      parts.add(&"    <text x=\"{bar_x + 11}\" y=\"{pct_y:.1f}\" fill=\"{dark_text}\" class=\"pct\">{pct_str}</text>")
      parts.add(&"    <text x=\"{bar_x + 11}\" y=\"{pct_y:.1f}\" fill=\"#FFFFFF\" clip-path=\"url(#{clip_id})\" class=\"pct\">{pct_str}</text>")

    if cfg.show_name:
      parts.add(&"    <text x=\"{bar_x + bar_w - 11}\" y=\"{name_y:.1f}\" text-anchor=\"end\" fill=\"{name_fill}\" fill-opacity=\"{name_opacity}\" class=\"name\">{safe_lang}</text>")

    parts.add("  </g>")

  if also_placements.len > 0:
    let base_y = pad_y + hero_block_h + also_top_gap
    for j, pl in also_placements:
      let r = pl.row
      let row_y = base_y + pl.line_idx * also_row_h
      let (vb, inner) = load_icon(cfg.icons_dir, r.lang, hero_rows.len + j, theme)
      let pct_str = fmt_pct(r.pct)
      let safe_lang = escape_xml(r.lang)
      let text_x = pl.x + float(also_icon) + 6.0
      parts.add("  <g>")
      parts.add(&"    <title>{safe_lang}: {pct_str}</title>")
      parts.add(&"    <svg x=\"{pl.x:.1f}\" y=\"{float(row_y) + 5.0:.1f}\" width=\"{also_icon}\" height=\"{also_icon}\" viewBox=\"{vb}\" preserveAspectRatio=\"xMidYMid meet\">{inner}</svg>")
      parts.add(&"    <text x=\"{text_x:.1f}\" y=\"{float(row_y) + 16.5:.1f}\" class=\"also-name\" fill=\"{also_name_fill}\">{safe_lang} <tspan fill=\"{also_pct_fill}\" class=\"also-pct\">{pct_str}</tspan></text>")
      parts.add("  </g>")

  parts.add("</svg>")
  parts.join("\n") & "\n"

proc main() =
  let cfg = parse_config()
  var totals = initTable[string, int]()

  if cfg.from_json.len > 0:
    let doc = parseJson(readFile(cfg.from_json))
    let src = if doc.hasKey("added"): doc["added"] else: doc
    for lang, val in src.pairs:
      totals[lang] = val.getInt()
  else:
    let now_utc = now().utc
    let since_time = now_utc - initDuration(days = cfg.days)
    let shallow_time = since_time - initDuration(days = 1)
    let since_iso = since_time.format("yyyy-MM-dd'T'HH:mm:ss'Z'")
    let shallow_date = shallow_time.format("yyyy-MM-dd")

    let repos = list_recent_repos(cfg, since_iso)
    echo &"Found {repos.len} repos pushed since {since_iso}"

    let tmp_base = getTempDir() / &"langbars_{getCurrentProcessId()}"
    createDir(tmp_base)
    defer: removeDir(tmp_base)

    for repo in repos:
      let counts = scan_repo_loc(cfg, repo, tmp_base, since_iso, shallow_date)
      for lang, loc in counts:
        totals[lang] = totals.getOrDefault(lang) + loc

  var filtered = initTable[string, int]()
  var grand_total = 0
  for lang, loc in totals:
    if lang.toLowerAscii() in cfg.exclude_langs:
      continue
    filtered[lang] = loc
    grand_total += loc

  if grand_total == 0:
    echo "No matching commits found in window; skipping SVG generation."
    return

  var all_rows: seq[LangRow] = @[]
  for lang, loc in filtered:
    let pct = (float(loc) / float(grand_total)) * 100.0
    if pct >= cfg.min_pct:
      all_rows.add(LangRow(lang: lang, loc: loc, pct: pct))

  all_rows.sort(proc(a, b: LangRow): int = cmp(b.loc, a.loc))

  let hero_end = min(cfg.top_count, all_rows.len)
  let hero_rows = all_rows[0 ..< hero_end]
  let also_end = min(hero_end + cfg.max_also, all_rows.len)
  let also_rows = if hero_end < also_end: all_rows[hero_end ..< also_end] else: @[]

  createDir(cfg.out_dir)
  let dark_path = cfg.out_dir / &"langs_{cfg.days}d_dark.svg"
  let light_path = cfg.out_dir / &"langs_{cfg.days}d_light.svg"
  writeFile(dark_path, render_svg(cfg, hero_rows, also_rows, "dark"))
  writeFile(light_path, render_svg(cfg, hero_rows, also_rows, "light"))

  if cfg.widget_out.len > 0:
    let widget_dir = parentDir(cfg.widget_out)
    if widget_dir.len > 0: createDir(widget_dir)
    let dark_rel = "./" & dark_path.replace("\\", "/")
    let light_rel = "./" & light_path.replace("\\", "/")
    let snippet =
      "<picture>\n" &
      &"  <source media=\"(prefers-color-scheme: dark)\" srcset=\"{dark_rel}\" />\n" &
      &"  <source media=\"(prefers-color-scheme: light)\" srcset=\"{light_rel}\" />\n" &
      &"  <img alt=\"Last {cfg.days} days language distribution\" src=\"{dark_rel}\" />\n" &
      "</picture>\n"
    writeFile(cfg.widget_out, snippet)

  echo &"Wrote {hero_rows.len} hero + {also_rows.len} secondary languages -> {dark_path}, {light_path}"
  for r in hero_rows:
    echo &"  [bar]  {r.lang:<12} {r.pct:>5.1f}%"
  for r in also_rows:
    echo &"  [also] {r.lang:<12} {r.pct:>5.1f}%"

when isMainModule:
  main()
