import Foundation
import UserNotifications
import SwiftUI

struct LocalReminder: Codable, Identifiable, Equatable {
  var id = UUID()
  var title: String
  var due: Date?
  var scheduled = false

  static func parse(_ text:String, now: Date = Date()) -> Self? {
    let clean = text.trimmingCharacters(in:.whitespacesAndNewlines)
    let lower = Incident.normalized(clean)
    guard !Incident.sensitive(lower), !Incident.excluded(lower),
          !Incident.refusesSharing(lower), !Incident.contains(lower,["don't","do not","cancel reminder","मत ","mat "]) else { return nil }
    let prefix = #"(?i)^(?:hey sidekick[, ]+)?(?:please |can you |could you )?(?:remind me|set (?:a )?reminder|mujhe yaad dilana|याद दिलाना|मुझे याद दिलाना)\b"#
    let suffix = #"(?i)\s+(?:yaad dila(?:na|o)|याद दिलाना|याद दिलाओ)[.!?।]*$"#
    guard clean.range(of:prefix,options:.regularExpression) != nil || clean.range(of:suffix,options:.regularExpression) != nil else { return nil }
    var task = clean.replacingOccurrences(of:prefix,with:"",options:.regularExpression)
      .replacingOccurrences(of:suffix,with:"",options:.regularExpression)
    var date: Date?
    let relative = #"(?i)(?:\b(?:in|after)\s+)?(\d{1,3}|one|two|three|five|ten|fifteen|thirty|ek|do|paanch|एक|दो|पांच)\s*(seconds?|minutes?|mins?|hours?|ghante|मिनट|घंटे|सेकंड)\b(?:\s+(?:from now|mein|baad|में|बाद))?"#
    let clock = #"(?i)\b(?:at|for)\s+(\d{1,2})(?::(\d{2}))?\s*([ap]\.?m\.?)?(?=\s|[,.!?]|$)"#
    func match(_ pattern:String) -> (Range<String.Index>,[String])? {
      guard let m = try? NSRegularExpression(pattern:pattern).firstMatch(in:task,range:NSRange(task.startIndex...,in:task)),
        let full = Range(m.range,in:task) else { return nil }
      return (full,(1..<m.numberOfRanges).map { i in
        Range(m.range(at:i),in:task).map { String(task[$0]).lowercased() } ?? ""
      })
    }
    let tomorrow = lower.contains("tomorrow")
    if !tomorrow, let (range,parts) = match(relative) {
      let nums = ["one":1,"two":2,"three":3,"five":5,"ten":10,"fifteen":15,"thirty":30,"ek":1,"do":2,"paanch":5,"एक":1,"दो":2,"पांच":5]
      if let n = Int(parts[0]) ?? nums[parts[0]], n > 0 {
        let unit = parts[1]
        let scale = unit.hasPrefix("h") || unit.hasPrefix("gh") || unit == "घंटे" ? 3600 : unit.hasPrefix("sec") || unit == "सेकंड" ? 1 : 60
        date = now.addingTimeInterval(Double(n*scale))
        task.removeSubrange(range)
      }
    } else if let (range,parts) = match(clock), var hour = Int(parts[0]) {
      let minute = Int(parts[1]) ?? 0
      let marker = parts[2]
      if minute < 60 && (marker.isEmpty ? (hour < 24 && (hour > 12 || hour == 0 || parts[0].hasPrefix("0"))) : (1...12).contains(hour)) {
        if !marker.isEmpty { hour = hour%12 + (marker.hasPrefix("p") ? 12 : 0) }
        let cal = Calendar.current
        let anchor = tomorrow ? cal.date(byAdding:.day,value:1,to:cal.startOfDay(for:now))! : now
        if let candidate = cal.date(bySettingHour:hour,minute:minute,second:0,of:anchor) {
          date = candidate > now ? candidate : cal.date(byAdding:.day,value:1,to:candidate)
          task.removeSubrange(range)
          task = task.replacingOccurrences(of:"tomorrow",with:"",options:.caseInsensitive)
        }
      }
    }
    task = task.trimmingCharacters(in:CharacterSet(charactersIn:" ,.!?।:"))
      .replacingOccurrences(of:#"(?i)^(?:to|for|that|mujhe|मुझे)\s+"#,with:"",options:.regularExpression)
      .replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression)
    return Self(title:String(task.prefix(240)),due:date)
  }
}

@MainActor extension Assistant {
  func addReminder(_ item: LocalReminder, quiet:Bool) async {
    let start = Date()
    var reply = tr("What should I remind you about?", "क्या याद दिलाऊँ?", "Kya yaad dilaun?")
    var failed = false
    if !item.title.isEmpty {
      reminders.insert(item,at:0)
      if !saveReminders() {
        reminders.removeFirst()
        failed = true
        reply = "I couldn’t save the reminder."
      } else if let date = item.due {
        let center = UNUserNotificationCenter.current()
        var scheduled = false
        if !isRehearsal, (try? await center.requestAuthorization(options:[.alert,.sound])) == true, date > Date() {
          let content = UNMutableNotificationContent()
          content.title = "Sidekick reminder"
          content.body = "Open Sidekick → Memory to view your reminder."
          content.sound = .default
          let trigger = UNTimeIntervalNotificationTrigger(timeInterval:max(1,date.timeIntervalSinceNow),repeats:false)
          do {
            try await center.add(UNNotificationRequest(identifier:item.id.uuidString,content:content,trigger:trigger))
            scheduled = true
          } catch { scheduled = false }
        }
        if let i = reminders.firstIndex(where:{$0.id == item.id}) {
          reminders[i].scheduled = scheduled
          if !saveReminders() { failed = true }
        }
        let when = date.formatted(date:.abbreviated,time:.shortened)
        reply = scheduled ? tr("Reminder set for "+when+".","रिमाइंडर सेट है, "+when,"Reminder set hai, "+when) :
          tr("Saved in Memory. No alert scheduled. Check notification permissions.","सेव किया। अलर्ट सेट नहीं हुआ।","Save kiya. Alert set nahi hua.")
        failed = failed || (!scheduled && !isRehearsal)
      } else {
        reply = tr("Saved in Memory without an alert. Give a time like 6 PM to schedule it.","सेव किया। अलर्ट के लिए समय भी बताएं।","Save kiya. Alert ke liye time bhi batayein.")
      }
    }
    let ms = Int(Date().timeIntervalSince(start)*1000)
    turns.append(Turn(input:"Reminder",answer:reply,decision:"On device · Reminder"))
    db.logs.append(Log(route:"Local · Reminder",ms:ms))
    feed.emit("Turn","Reminder",failed ? "Save or notification unavailable" : isRehearsal ? "Rehearsal · alert not scheduled" : item.title.isEmpty ? "Needs a task" : item.due == nil ? "Saved without alert" : "Local alert scheduled",online:connected,ms:ms,status:failed ? "failed":"observed")
    signalRoute("On device","Local reminder")
    if db.speak && !quiet { voice.say(reply,locale) }
  }
  var reminderFile:URL { file.deletingLastPathComponent().appending(path:"reminders.json") }
  func saveReminders() -> Bool {
    if isRehearsal { return true }
    guard remindersWritable else { return false }
    do {
      try JSONEncoder().encode(reminders).write(to:reminderFile,options:[.atomic,.completeFileProtection])
      var url = reminderFile
      var flags = URLResourceValues()
      flags.isExcludedFromBackup = true
      try url.setResourceValues(flags)
      return true
    } catch { return false }
  }
  func finishReminder(_ item:LocalReminder) {
    let before = reminders
    reminders.removeAll { $0.id == item.id }
    guard saveReminders() else { reminders = before; error = "Could not update reminders."; return }
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers:[item.id.uuidString])
    center.removeDeliveredNotifications(withIdentifiers:[item.id.uuidString])
  }
}

struct ReminderShelf: View {
  @ObservedObject var a:Assistant
  var body:some View {
    VStack(alignment:.leading,spacing:12) {
      Label("Reminders · \(a.reminders.count)",systemImage:"bell.badge").font(.studio(18))
      if a.reminders.isEmpty { Text("Say “Remind me in ten minutes to call home.”").font(.footnote).foregroundStyle(Color.muted) }
      ForEach(a.reminders) { item in
        HStack {
          VStack(alignment:.leading) {
            Text(item.title)
            Text(item.due?.formatted(date:.abbreviated,time:.shortened) ?? "No time").font(.caption).foregroundStyle(Color.muted)
            if !item.scheduled { Text("No alert scheduled").font(.caption).foregroundStyle(Color.gold) }
          }
          Spacer()
          Button { a.finishReminder(item) } label: { Image(systemName:"checkmark.circle").font(.title2).frame(width:44,height:44) }.accessibilityLabel("Complete reminder").disabled(a.busy)
        }
      }
    }.card()
  }
}
