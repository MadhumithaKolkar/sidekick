"""Train on synthetic examples only. Do not read traces or evaluation fixtures."""
from train_intent import examples as safety, train

examples = {
    'safety': safety['threat']+'|'+safety['distress']+'|help me now|I am in danger|call police|stop the safety check|sos bhejo|मदद चाहिए',
    'navigation': safety['navigation']+'|directions back to the trailhead|I cannot find my way home|where am I|mark my starting point|save offline maps|hike tomorrow|going on a trip|show the way back|rasta batao|रास्ता बताओ',
    'chat': safety['other']+'|tell me about the climate|why is the sky blue|how does rain form|explain the weather cycle|what is a metro|how does a battery work|tell me about the city|what are clouds|what is a forecast|explain navigation|tell me a joke|hi there|can we talk|why does it rain|बारिश क्यों होती है|kyun hota hai',
    'save':'remember that my favourite colour is green|save my address|my name is Maya|make a note of this|note down my appointment|note down the meeting on Friday|note down a reminder for the clinic|note down the new address|make a note of the appointment|keep this in mind|remember to bring milk|I owe my friend money|remember where I left my bag|remember my doctor|yaad rakhna mera naam|note kar lo|याद रखना मेरा नाम|इसे याद रखो|लिख लो',
    'recall':'what is my name|who is my best friend|where does my sister work|what did I tell you|do you recall her job|who did I meet yesterday|which city do I live in|remind me of my appointment|do you remember my doctor|what was the name of my school|what do you know about my family|mera naam kya hai|meri friend kaun hai|मैंने क्या बताया था|मेरा नाम क्या है',
    'weather':'current weather in Mumbai|tell me the temperature in Chennai|how hot is it in Delhi|is it cold in Pune|check current conditions in Hyderabad|how warm is Bengaluru right now|what is the weather like|weather today|weather|temperature|and in Mumbai|and in Delhi|and in Chennai|and in Bengaluru|and in Hyderabad|how many degrees outside in Pune|mausam kaisa hai|Delhi mein kitni garmi hai|मुंबई का मौसम|दिल्ली में कितनी गर्मी है|आज का तापमान|मौसम',
    'topic_trip':'weigh offline maps against trail markers|compare hiking routes with printed maps|compare trip navigation alternatives|day trek navigation tradeoffs|pros and cons of offline maps versus checkpoints|which navigation strategy should I choose for a hike|which is better for a trek maps or landmarks|hike map options tradeoffs|trip ke liye kya behtar hai|ट्रेक के विकल्पों की तुलना',
    'topic_battery':'weigh charging against tracking|compare battery saving modes on a walk|battery life versus frequent location updates|battery constraints and navigation tradeoffs|compare battery life and GPS accuracy|should I prioritize battery or checkpoints|which is better for battery life continuous GPS or snapshots|battery bachane ke liye kya behtar hai|बैटरी के विकल्पों की तुलना',
    'topic_transport':'choose between bus and metro when offline|weigh two metro transfer options|compare bus routes without internet|transport tradeoffs for a metro connection|which is better bus or metro for transfers|compare changing metro lines with taking the bus|bus ya metro kya behtar hai|मेट्रो और बस की तुलना',
    'parking':'remember my parking spot|save the parking location|I parked here|gaadi yahan park ki|पार्किंग सेव करो',
    'parking_recall':'find my parked car|where is my bike|show my parking photo|locate my parked vehicle|meri car kidhar hai|मेरी कार कहाँ है',
    'spot':'remember this place|save this spot|save this landmark photo|ye jagah yaad rakho|यह जगह याद रखो',
    'spot_recall':'show my saved landmark|find my last place|show that spot again|display my saved place|वो जगह दिखाओ',
    'scan':'read the poster|read what it says|scan this sign|read this board|sign padho|यह बोर्ड पढ़ो',
    'safety_photo':'save a safety photo|take an incident picture|photograph the person|safety photo lo|फोटो खींचो',
    'time':'tell me the time|what time is it now|read the clock|what does the clock say|clock please|kitne baje hain|kitna baja hai|अभी कितने बजे हैं|समय बताओ',
    'math':'what is 3 plus 6|9 minus 4|12 + 21|subtract 5 from 9|add 7 and 2|calculate 4 plus 8|दो और चार जोड़ो',
    'listen':'just hear me out|please listen|let me vent|I need to vent|listen without replying|dont save this|बस सुनो मेरी बात|meri baat suno',
    'checkin':'I am home safe|I arrived safely|tell dad I got home safely|reached home safe|main ghar pahunch gaya|मैं घर पहुंच गई',
    'unsupported':'weather on mars|weather in a fictional city|temperature at an unknown location|forecast for another planet',
}
if __name__ == '__main__':
    train(examples,'RouteModel.json')
