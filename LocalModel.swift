import Foundation
import llama

actor LocalModel {
  static let shared = LocalModel()
  private var model: OpaquePointer?
  private var context: OpaquePointer?
  func warm() {
    if context == nil { _ = respond("Say hi", language: "English", history: []) }
  }
  private func prepare() -> Bool {
    if context != nil { return true }
    guard let path = Bundle.main.path(forResource: "sidekick", ofType: "gguf") else { return false }
    llama_backend_init()
    var p = llama_model_default_params()
    #if targetEnvironment(simulator)
      p.n_gpu_layers = 0
    #endif
    guard let m = path.withCString({ llama_model_load_from_file($0, p) }) else { return false }
    var c = llama_context_default_params()
    c.n_ctx = 1024
    c.n_batch = 1024
    c.n_threads = 4
    c.n_threads_batch = 4
    guard let ctx = llama_init_from_model(m, c) else {
      llama_model_free(m)
      return false
    }
    model = m
    context = ctx
    return true
  }
  func respond(_ question: String, language: String, history: [String]) -> String? {
    guard prepare(), let ctx = context, let vocab = llama_model_get_vocab(model) else { return nil }
    func clean(_ text: String) -> String {
      String(text.prefix(240)).replacingOccurrences(of: "<|", with: "")
    }
    let style: String
    switch language {
    case "Hindi": style = "सरल हिंदी में एक छोटा जवाब दो।"
    case "Hinglish": style = "Use conversational Roman Hindi with familiar English words. Ask helpful questions naturally."
    default: style = "Use natural spoken English."
    }
    var prompt =
      "<|im_start|>system\nYou are Sidekick, a friendly voice companion. \(style) Answer the actual question directly in one or two short sentences. Use the previous exchange for follow-ups. Be calm and specific. If someone feels unsafe or mentions danger, ask if they are in immediate danger now. Never suggest music, distraction or confronting anyone in a safety situation. Never promise rescue or imply an alert was sent. Avoid empty reassurance. If unsure say you don't know. No live information or personal memory. Never claim to take actions.<|im_end|>\n"
    for (i, text) in history.suffix(4).enumerated() {
      prompt += "<|im_start|>\(i%2==0 ? "user":"assistant")\n\(clean(text))<|im_end|>\n"
    }
    prompt += "<|im_start|>user\n\(clean(question))<|im_end|>\n<|im_start|>assistant\n"
    var tokens = [llama_token](repeating: 0, count: 930)
    let count = prompt.withCString {
      llama_tokenize(vocab, $0, Int32(prompt.utf8.count), &tokens, 930, false, true)
    }
    guard count > 0, let sampler = llama_sampler_init_greedy() else { return nil }
    defer { llama_sampler_free(sampler) }
    llama_memory_clear(llama_get_memory(ctx), true)
    var output = [UInt8]()
    var n = count
    for _ in 0..<64 {
      let status = tokens.withUnsafeMutableBufferPointer {
        llama_decode(ctx, llama_batch_get_one($0.baseAddress, n))
      }
      guard status == 0, !Task.isCancelled else { return nil }
      let token = llama_sampler_sample(sampler, ctx, -1)
      if llama_vocab_is_eog(vocab, token) { break }
      var piece = [CChar](repeating: 0, count: 256)
      let length = llama_token_to_piece(vocab, token, &piece, 256, 0, false)
      guard length >= 0 else { return nil }
      output.append(contentsOf: piece.prefix(Int(length)).map { UInt8(bitPattern: $0) })
      tokens[0] = token
      n = 1
      let text = String(decoding: output, as: UTF8.self)
      if text.filter({ "।!?.".contains($0) }).count >= 2 || text.contains("\n")
      {
        break
      }
    }
    let result = String(decoding: output, as: UTF8.self).trimmingCharacters(
      in: .whitespacesAndNewlines)
    return result.isEmpty ? nil : result
  }
}
