import std/[os, parseopt, strformat, strutils]

proc render_template(tpl_path, widgets_dir, out_path: string) =
  let raw = readFile(tpl_path)
  var out_lines: seq[string] = @[]

  for line in raw.splitLines():
    let trimmed = line.strip()
    if trimmed.startsWith("<!-- widget:") and trimmed.endsWith("-->"):
      let name = trimmed[12 ..< trimmed.len - 3].strip()
      let widget_path = widgets_dir / (name & ".md")
      if not fileExists(widget_path):
        raise newException(IOError, &"Missing widget fragment: {widget_path}")
      out_lines.add(readFile(widget_path).strip(leading = false, trailing = true))
    else:
      out_lines.add(line)

  writeFile(out_path, out_lines.join("\n").strip(leading = false, trailing = true) & "\n")
  echo &"Rendered {out_path} from {tpl_path}"

proc main() =
  var tpl_path = "README.tpl.md"
  var widgets_dir = "widgets"
  var out_path = "README.md"

  var p = initOptParser(commandLineParams())
  while true:
    p.next()
    case p.kind
    of cmdEnd: break
    of cmdShortOption, cmdLongOption:
      case p.key.toLowerAscii()
      of "template", "tpl": tpl_path = p.val
      of "widgets_dir", "widgets-dir": widgets_dir = p.val
      of "out": out_path = p.val
      else: discard
    of cmdArgument: discard

  render_template(tpl_path, widgets_dir, out_path)

when isMainModule:
  main()
