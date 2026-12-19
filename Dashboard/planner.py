"""Optional loopback Gemini proxy. Only validated categories enter the prompt."""
import json
import os
import urllib.request
import urllib.error
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

KEY = os.getenv("GEMINI_API_KEY","").strip()
MODEL="gemini-3.1-flash-lite"
PROMPTS={
 "trip":"Prepare for a day hike with limited signal. Compare two ways to keep offline navigation usable and list a backup.",
 "battery":"Compare conserving battery versus collecting location checkpoints on a long trip. Give a short practical plan.",
 "transport":"Compare two practical ways to plan a public transport transfer without mobile data. Include a fallback."
}
LANGUAGES={"English","Hindi","Hinglish"}
def generate(obj):
    if set(obj)!={"topic","language"} or obj["topic"] not in PROMPTS or obj["language"] not in LANGUAGES:
        raise ValueError("Unsupported fields")
    prompt=PROMPTS[obj["topic"]]+" Reply in "+obj["language"]+" in 45 words or less. No emergency or medical advice, no claim of live data. Plain speech."
    if len(prompt.encode())>450:raise ValueError("Too long")
    if not KEY:raise RuntimeError("No credential")
    data=json.dumps({"contents":[{"parts":[{"text":prompt}]}],"generationConfig":{"maxOutputTokens":192,"temperature":0.2,"thinkingConfig":{"thinkingLevel":"minimal"}}}).encode()
    req=urllib.request.Request("https://generativelanguage.googleapis.com/v1beta/models/"+MODEL+":generateContent",data=data,headers={"Content-Type":"application/json","x-goog-api-key":KEY})
    class RejectRedirects(urllib.request.HTTPRedirectHandler):
        def redirect_request(self,*args):return None
    with urllib.request.build_opener(RejectRedirects()).open(req,timeout=8) as response:
        result=json.load(response)
    usage=result["usageMetadata"]
    count=int(usage["promptTokenCount"])
    output=int(usage["totalTokenCount"])-count
    if not 0<count<=512 or not 0<=output<=192:raise ValueError("Unexpected billing")
    answer=result["candidates"][0]["content"]["parts"][0]["text"]
    return {"text":answer,"input":count,"output":output}
class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def log_request(self, code="-", size="-"): print("Relay HTTP",code,flush=True)
    def do_POST(self):
        if self.path!="/plan" or self.headers.get("Host")!="127.0.0.1:8766" or self.headers.get("Origin") or self.headers.get("Content-Type")!="application/json":return self.send_error(403)
        try:
            length=int(self.headers.get("Content-Length",0))
            if not 0<length<128:raise ValueError()
            result=generate(json.loads(self.rfile.read(length)))
            body=json.dumps(result).encode()
        except urllib.error.HTTPError as e:
            print("Provider HTTP",e.code,json.loads(e.read()).get("error",{}).get("status"),flush=True)
            return self.send_error(503)
        except Exception as e:
            print("Relay error",type(e).__name__,flush=True)
            return self.send_error(503)
        self.send_response(200)
        self.send_header("Content-Type","application/json")
        self.send_header("Content-Length",str(len(body)))
        self.end_headers()
        self.wfile.write(body)
if __name__=="__main__":
    if not KEY:raise SystemExit("GEMINI_API_KEY is not set. Local-only mode remains available.")
    ThreadingHTTPServer(("127.0.0.1",8766),Handler).serve_forever()
