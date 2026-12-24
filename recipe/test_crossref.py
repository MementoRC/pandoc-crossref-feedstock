import pathlib
import subprocess

src = pathlib.Path("test_crossref.md")
src.write_text(
    "![A figure](fig.png){#fig:a}\n\nSee @fig:a for details.\n",
    encoding="utf-8",
)
out = subprocess.run(
    ["pandoc", "--filter", "pandoc-crossref", "-t", "plain", str(src)],
    check=True,
    capture_output=True,
    text=True,
    encoding="utf-8",
).stdout
print(out)
out_norm = out.lower().replace("\u00a0", " ")
assert "fig. 1" in out_norm, out
