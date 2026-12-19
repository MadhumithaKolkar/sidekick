"""Rebuild the bundled multilingual ridge classifier with Python 3 and NumPy."""
import json
import unicodedata
from pathlib import Path
import numpy as np

examples = {
    "threat": """a stranger keeps staring at me|someone is tailing me|this car keeps coming back|that man is watching me|someone is chasing me|he won't leave me alone|they are blocking my way|I feel threatened|a bike keeps trailing me|I feel unsafe|someone is following me|he is getting closer|I think I'm being stalked|कोई मेरे पीछे आ रहा है|वो मुझे घूर रहा है|कोई मेरा पीछा कर रहा है|मुझे खतरा लग रहा है|मेरा रास्ता रोक लिया|एक आदमी पीछे पड़ा है|वो मुझे अकेला नहीं छोड़ रहा|koi mere peeche aa raha hai|woh mujhe ghoor raha hai|mujhe khatra lag raha hai|ye banda peecha kar raha hai|ek gaadi peeche padi hai|ye aadmi mera rasta rok raha hai|bike wala follow kar raha hai""",
    "distress": """my heart is racing|I am terrified|I can't calm down|I'm shaking all over|I feel really anxious|I'm overwhelmed right now|I feel like panicking|my hands are trembling|I am freaking out|I feel scared|I need help calming down|I feel uneasy|मेरा दिल तेज धड़क रहा है|मुझे घबराहट हो रही है|मेरे हाथ कांप रहे हैं|मुझे बहुत डर लग रहा है|मैं घबरा गई हूं|मुझे बेचैनी हो रही है|dil bahut tez dhadak raha hai|bahut ghabrahat ho rahi hai|mujhe darr lag raha hai|haath kaanp rahe hain|mujhe bahut tension hai|main ghabra gayi|mera heart race kar raha hai|dil zor se dhadakne laga|meri heartbeat bahut fast hai|dil ki dhadkan tez ho gayi|meri saans phool rahi hai|mera pura badan kaanp raha hai""",
    "memory": """remember where I left this|save this for later|what did I tell you|who is my friend|remember my sister's name|what's her name|do you remember that book|where did I park|याद रखना|मैंने क्या बताया था|मेरे दोस्त का नाम क्या है|इसे याद रखो|yaad rakhna|maine kya bataya tha|yaad hai meri friend ka naam""",
    "navigation": """I am lost|show me the map|how do I get back|I lost my way|save a landmark|download a map|where is the station|find my route|take me back to the trail|मैं रास्ता भूल गई|नक्शा दिखाओ|वापस कैसे जाऊं|raasta bhool gaya|wapas kaise jaaun|map dikhao""",
    "other": """hello how are you|what is the time|tell me a story|what is the weather|I'm safe|he is my friend|I am not scared|nobody is following me|I'm watching a movie|a racing car|I like that bike|I am fine now|please stop|what is anxiety|what is stalking|scared of spiders|नमस्ते|मैं ठीक हूं|कोई खतरा नहीं है|आज मौसम कैसा है|मैं फिल्म देख रही हूं|sab theek hai|main safe hoon|darr nahi lag raha|aaj kya kar rahe ho|kya haal hai|wo mera dost hai|वो मेरी दोस्त है|यह मेरी बहन है|मेरा भाई घर पर है|मेरी सहेली आई है|my friend is at home|my brother is here|meri behen ghar par hai|mera bhai aa raha hai"""
}

def features(text):
    text = unicodedata.normalize("NFC", text.lower())
    words = ''.join(c if unicodedata.category(c)[0] in 'LMN' else ' ' for c in text).split()
    result = {'='+w for w in words}
    for word in words:
        w = '^'+word+'$'
        for n in (3, 4):
            result.update(w[i:i+n] for i in range(len(w)-n+1))
    return result

def train(examples, filename):
    rows = [(i, features(s)) for i, group in enumerate(examples.values()) for s in group.split('|')]
    vocab = sorted(set.union(*(f for _, f in rows)))
    x = np.array([[k in f for k in vocab] for _, f in rows], dtype=float)
    x /= np.linalg.norm(x, axis=1, keepdims=True)
    y = np.eye(len(examples))[[i for i, _ in rows]]
    weights = x.T @ np.linalg.solve(x @ x.T + 0.2 * np.eye(len(x)), y)
    model = dict(labels=list(examples), weights=dict(zip(vocab, np.rint(weights*10000).astype(int).tolist())))
    Path(__file__).resolve().parents[1].joinpath(filename).write_text(
        json.dumps(model, ensure_ascii=False, separators=(',', ':'))+'\n')
    print(len(rows), len(vocab))

if __name__ == '__main__':
    train(examples, 'IntentModel.json')
