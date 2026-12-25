import SwiftUI

struct RelayPanel: View {
    @Bindable var relay: RelayModel
    @Environment(\.dismiss) private var dismiss
    @State private var entry = ""
    @State private var copied = false
    @State private var confirming = false

    private var code: String {
        entry.filter { !$0.isWhitespace && $0 != "-" }
    }

    private var valid: Bool {
        code.count == 32 && code.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                Text(String(localized: "Teemo Across Macs")).font(.system(size:18,weight:.bold))
                status
                Spacer()
                Button { dismiss() } label: {
                    Text(String(localized: "Done")).font(.system(size:12,weight:.medium))
                        .padding(.horizontal,15).frame(height:29)
                        .background(.white.opacity(0.92),in:Capsule())
                        .contentShape(Capsule())
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
            }
            EdgePreview().frame(height:105)
            Text(String(localized: "Connect both Macs to the same local network.\nInstall Teemo and turn on Universal Control on both."))
                .font(.system(size:13)).lineSpacing(3)
                .multilineTextAlignment(.center)
                .foregroundStyle(graphite2)
                .frame(height:39)
            Group {
                if relay.paired { controls } else { pairing }
            }
            .padding(.horizontal,20)
            .frame(width:442,height:166)
            .background(.white.opacity(0.91),in:RoundedRectangle(cornerRadius:22,style:.continuous))
            .padding(.top,16)
            note.frame(height:42).padding(.top,5)
        }
        .frame(width:442)
        .frame(width:490,height:436)
        .background(paper)
        .foregroundStyle(graphite)
        .font(.system(size:13))
        .tint(.orange)
        .preferredColorScheme(.light)
        .onDisappear { entry = "" }
        .alert(String(localized: "Forget this pairing on this Mac?"),isPresented:$confirming) {
            Button(String(localized: "Cancel"),role:.cancel) {}
            Button(String(localized: "Forget Pairing"),role:.destructive) {
                entry = ""
                copied = false
                relay.forget()
            }
        } message: {
            Text(String(localized: "You’ll need to pair the Macs again to reconnect."))
        }
    }

    private var status: some View {
        let online = relay.enabled && relay.linked
        let text = !relay.paired ? String(localized: "Off") : !relay.enabled ? String(localized: "Paused") : online ? String(localized: "Connected") : String(localized: "Waiting")
        return HStack(spacing:5) {
            Circle().fill(online ? Color.green : relay.enabled ? yellow : graphite2.opacity(0.53))
                .frame(width:7,height:7)
            Text(text).font(.system(size:12,weight:.medium)).foregroundStyle(graphite2)
        }
    }

    private var pairing: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text(String(localized: "Pair a new Mac")).font(.system(size:14,weight:.semibold))
                    Text(String(localized: "Create a code to use on the other Mac."))
                        .font(.system(size:12)).foregroundStyle(graphite2)
                }
                Spacer()
                pill(String(localized: "Create Code"),accent:true) { relay.create() }
            }
            Divider().padding(.vertical,14)
            HStack {
                Text(String(localized: "Already have a code?")).font(.system(size:14,weight:.semibold))
                Spacer()
                if !entry.isEmpty {
                    Text("\(code.count) / 32").monospacedDigit()
                        .font(.system(size:11)).foregroundStyle(graphite2)
                }
            }
            HStack(spacing:10) {
                SecureField(String(localized: "Paste the code from the other Mac"),text:$entry)
                    .textFieldStyle(.plain)
                    .font(.system(size:12,design:.monospaced))
                    .padding(.horizontal,10).frame(height:32)
                    .background(.black.opacity(0.045),in:RoundedRectangle(cornerRadius:9))
                    .accessibilityLabel(String(localized: "32-character pairing code"))
                    .onSubmit { join() }
                pill(String(localized: "Join"),accent:valid) { join() }
                    .disabled(!valid)
                    .opacity(valid ? 1:0.54)
            }.padding(.top,8)
        }
    }

    private func join() {
        guard valid else { return }
        relay.join(code)
        if relay.paired { entry = "" }
    }

    private var detail: String {
        if !relay.enabled { return String(localized: "Your pairing is saved. Resume to let Teemo follow you again.") }
        if relay.linked { return relay.here ? String(localized: "Teemo is on this Mac.") : String(localized: "Teemo is on the other Mac.") }
        if relay.host { return String(localized: "Copy the code, paste it into Teemo on the other Mac, then click Join.") }
        return String(localized: "Turn on Teemo Across Macs on the other Mac.")
    }

    private var controls: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                Text(relay.statusText).font(.system(size:14,weight:.semibold))
                    .lineLimit(2).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                Button {
                    relay.copyCode()
                    copied = relay.error == nil
                } label: {
                    Label(copied ? String(localized: "Copied"):String(localized: "Copy Code"),systemImage:copied ? "checkmark":"doc.on.doc")
                        .font(.system(size:12,weight:.medium))
                        .frame(width:109,height:30)
                        .background(relay.host && relay.enabled && !relay.linked && !copied ?
                                    yellow:.black.opacity(0.052),in:Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .task(id:copied) {
                    guard copied else { return }
                    try? await Task.sleep(for:.seconds(2))
                    if !Task.isCancelled { copied = false }
                }
            }
            Text(detail).font(.system(size:12)).foregroundStyle(graphite2)
                .lineLimit(2).padding(.top,9)
            Divider().padding(.vertical,16)
            HStack(spacing:10) {
                Button(String(localized: "Forget Pairing…")) { confirming = true }
                    .buttonStyle(.plain)
                    .font(.system(size:12)).foregroundStyle(graphite2)
                Spacer()
                pill(relay.enabled ? String(localized: "Pause Link"):String(localized: "Resume"),accent:!relay.enabled) { relay.toggle() }
                if relay.enabled {
                    pill(String(localized: "Bring Teemo Here"),accent:!relay.here) { relay.summon() }
                        .disabled(relay.here)
                        .opacity(relay.here ? 0.55:1)
                }
            }
        }
    }

    private var note: some View {
        let malformed = !relay.paired && !code.isEmpty && !valid
        let invalid = String(localized: "Enter 32 characters using only digits and the letters A to F.")
        let fallback = String(localized: "Teemo follows you to the Mac you’re using. No screen setup needed.")
        let message = relay.error ?? (malformed ? invalid:fallback)
        return Text(message)
            .font(.system(size:12)).multilineTextAlignment(.center)
            .foregroundStyle(relay.error != nil || malformed ? Color(red:0.70,green:0.19,blue:0.10):graphite2)
            .lineLimit(2).help(message)
    }

    private func pill(_ title:String,accent:Bool,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Text(title).font(.system(size:12,weight:.semibold))
                .padding(.horizontal,17).frame(minWidth:74,minHeight:32)
                .background(accent ? yellow:.black.opacity(0.052),in:Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }
}
