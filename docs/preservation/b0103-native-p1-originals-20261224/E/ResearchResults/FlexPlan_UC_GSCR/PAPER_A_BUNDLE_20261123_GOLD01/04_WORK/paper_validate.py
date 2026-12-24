import csv,hashlib,json,re,subprocess
from pathlib import Path
import pypdfium2 as pdfium
from PIL import Image
p=Path(__file__).resolve().parent.parent
doc=pdfium.PdfDocument(str(p/"04_PAPER_A.pdf"))
imgs=[];heads=[]
for k,page in enumerate(doc):
    text=page.get_textpage().get_text_range()
    assert "??" not in text and len(text)>250
    heads.append(dict(page=k+1,chars=len(text),first=text.splitlines()[0]))
    im=page.render(scale=1.3).to_pil().convert("RGB");im.save(p/"04_WORK"/f"review-page-{k+1}.png")
    im.thumbnail((345,488));imgs.append(im)
sheet=Image.new("RGB",(3*355,((len(imgs)+2)//3)*507),"#cad1d2")
for ix,img in enumerate(imgs):sheet.paste(img,((ix%3)*355,(ix//3)*507))
sheet.save(p/"04_WORK"/"contact-final.png")
runtime=(p/"04_WORK/tectonic_run.txt").read_text(encoding="utf-8-sig")
assert "Running BibTeX" in runtime and "Running xdvipdfmx" in runtime
log=(p/"04_PAPER_A.log").read_text(encoding="utf8")
assert not re.search(r"LaTeX Warning:|Overfull \\[hv]box|undefined references|Citation .* undefined|^! ",log,re.M)
bib=(p/"04_PAPER_A.bbl").read_text(encoding="utf8")
assert bib.count(r"\bibitem{")==8
for n in ["04_fig_cost.pdf","04_fig_portfolio.pdf","04_fig_diagnostics.pdf"]:
    assert len(pdfium.PdfDocument(str(p/n)))==1
H=lambda f:hashlib.sha256((p/f).read_bytes()).hexdigest()
with (p/"04_PAPER_CLAIM_TO_EVIDENCE.csv").open(encoding="utf8") as f:
    cc=list(csv.DictReader(f))
for row in cc:
    assert [H(x) for x in row["source_files"].split(";")]==row["source_sha256_in_same_order"].split(";")
version=subprocess.check_output(["tectonic","-V"],text=True).strip()
f2=json.loads((p/"02_INDEPENDENT_ACCEPTANCE.json").read_text(encoding="utf-8-sig"))
for f,sha in f2["artifact_sha256"].items():assert H(f)==sha
records=[version,"Command: tectonic --keep-logs --keep-intermediates 04_PAPER_A.tex",
         "BibTeX 0.99d completed; 8 cited records resolved.",
         f"{len(doc)} manuscript pages rendered, 3 figure PDFs parsed, {len(cc)} claim rows linked.",
         "No unresolved labels/citations or overfull TeX boxes. Original terminal records Fontconfig default-config discovery warning; fonts rendered.",
         "SHA256 04_PAPER_A.log "+H("04_PAPER_A.log"),"SHA256 04_PAPER_A.pdf "+H("04_PAPER_A.pdf"),
         "SHA256 02_INDEPENDENT_ACCEPTANCE.json "+H("02_INDEPENDENT_ACCEPTANCE.json")]
(p/"04_BUILD.log").write_text("\n".join(records)+"\n",encoding="utf8")
print("\n".join(records))
print(json.dumps(heads,ensure_ascii=True))
