from pypdf import PdfReader
import json

# Read Knowledge base PDF
try:
    reader = PdfReader("./data/MyKnowledgeBase.pdf")
    knowledge_base = ""
    for page in reader.pages:
        text = page.extract_text()
        if text:
            knowledge_base += text
except FileNotFoundError:
    knowledge_base = "Knowledge base not available"

# Read other data files
with open("./data/summary.txt", "r", encoding="utf-8") as f:
    summary = f.read()

with open("./data/style.txt", "r", encoding="utf-8") as f:
    style = f.read()

with open("./data/facts.json", "r", encoding="utf-8") as f:
    facts = json.load(f)
