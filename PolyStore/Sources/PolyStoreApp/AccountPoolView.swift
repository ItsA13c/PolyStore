import SwiftUI
import PolyCore

struct AccountPoolView: View {
    @EnvironmentObject private var model: StoreModel
    @State private var showAddSheet = false
    @State private var selectedAccount: AppleAccount?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                summaryCard
                controlsCard
                SectionHeaderLabel(text: "Accounts")
                accountsCard
                Text("New installs automatically use a healthy Apple ID with free App IDs. Existing apps keep their original Team ID so updates preserve data.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.polyMuted)
                    .padding(.horizontal, 24)
                Spacer(minLength: 48)
            }
            .padding(.top, 8)
        }
        .background(Color.polyBG.ignoresSafeArea())
        .navigationTitle("Apple ID Pool")
        .navigationBarTitleDisplayMode(.large)
        .sheet(isPresented: $showAddSheet) { AddAccountSheet() }
        .confirmationDialog(
            selectedAccount?.email ?? "Account",
            isPresented: Binding(get: { selectedAccount != nil }, set: { if !$0 { selectedAccount = nil } }),
            titleVisibility: .visible
        ) {
            if let acct = selectedAccount {
                if acct.id != model.settings.activeAccountID {
                    Button("Set as Default") { model.setActiveAccount(acct.id) }
                }
                Button("Sign Out", role: .destructive) { model.removeAccount(acct.id) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var summaryCard: some View {
        let s = model.poolSummary
        let tone: QuotaPill.Tone = s.unlimited ? .accent : s.totalLeft == 0 && s.accountCount > 0 ? .bad : s.totalLeft <= 2 ? .warn : .accent
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                if s.unlimited {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("∞").font(.system(size: 32, weight: .bold)).foregroundStyle(.white)
                        Text("App IDs").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.polyMuted)
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(s.totalLeft)").font(.system(size: 30, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                        Text("/ \(s.totalMax) free").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.polyMuted)
                    }
                }
                Spacer()
                QuotaPill(text: s.auto ? "Auto Pool" : "Manual", tone: .accent)
            }
            Text(summarySubtitle(s))
                .font(.system(size: 13))
                .foregroundStyle(Color.polyMuted)
            QuotaBar(fraction: s.progressFraction, tone: tone, height: 7)
            HStack(spacing: 0) {
                statCell("\(s.accountCount)", "Accounts", color: .white)
                statCell("\(s.totalApps)", "Apps", color: .white)
                statCell("\(s.needsAuth)", "Need auth", color: s.needsAuth > 0 ? .polyBad : .polyGood)
            }
            .padding(.top, 8)
            .overlay(alignment: .top) { Divider().background(Color.polyLine) }
        }
        .padding(16)
        .oledCard()
        .padding(.horizontal, 16)
    }

    private func summarySubtitle(_ s: PoolSummary) -> String {
        if s.accountCount == 0 { return "Add one or more Apple IDs to pool App IDs." }
        if s.unlimited { return "Paid developer team available." }
        if s.unchecked > 0 { return "\(s.unchecked) account(s) not checked yet" }
        if let exp = s.nextExpiry {
            let f = DateFormatter(); f.dateStyle = .medium
            return "Next slot resets \(f.string(from: exp))"
        }
        return "Ready for new installs"
    }

    private func statCell(_ value: String, _ label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 17, weight: .bold)).monospacedDigit().foregroundStyle(color)
            Text(label).font(.system(size: 11.5)).foregroundStyle(Color.polyMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var controlsCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                IconBadge(systemName: "sparkles", color: Color(hex: "06B6D4"))
                Toggle(isOn: Binding(
                    get: { model.settings.poolAuto },
                    set: { model.settings.poolAuto = $0; model.saveSettings() }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auto-select account").font(.system(size: 16)).foregroundStyle(.white)
                        Text("Fail over to an account with free App IDs.").font(.system(size: 12)).foregroundStyle(Color.polyMuted)
                    }
                }
                .tint(Color.polyButton)
            }
            .padding(14)
            Divider().background(Color.polyLine).padding(.leading, 56)
            Button {
                Task { await model.checkAllQuotas() }
            } label: {
                HStack(spacing: 12) {
                    IconBadge(systemName: "arrow.clockwise", color: Color(hex: "0A84FF"))
                    Text("Check all quotas").font(.system(size: 16, weight: .medium)).foregroundStyle(Color.polyAccent)
                    Spacer()
                }
                .padding(14)
            }
        }
        .oledCard()
        .padding(.horizontal, 16)
    }

    private var accountsCard: some View {
        VStack(spacing: 0) {
            ForEach(model.accounts) { acct in
                Button { selectedAccount = acct } label: {
                    accountRow(acct)
                }
                .buttonStyle(.plain)
                Divider().background(Color.polyLine).padding(.leading, 56)
            }
            Button { showAddSheet = true } label: {
                HStack(spacing: 12) {
                    IconBadge(systemName: "plus", color: Color(hex: "22C55E"))
                    Text("Add Apple ID").font(.system(size: 16, weight: .medium)).foregroundStyle(.white)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.polyMuted)
                }
                .padding(14)
            }
        }
        .oledCard()
        .padding(.horizontal, 16)
    }

    private func accountRow(_ acct: AppleAccount) -> some View {
        let isDefault = acct.id == model.settings.activeAccountID || (model.settings.activeAccountID.isEmpty && acct.id == model.accounts.first?.id)
        let appCount = model.installed.filter { $0.team == acct.teamID && $0.certSerial.isEmpty }.count
        let q = acct.quota
        let left = q?.left
        let maxN = q?.max ?? AccountQuota.defaultFreeMax
        let tone: QuotaPill.Tone = !acct.isFreeEffective ? .good : (left ?? 10) == 0 ? .bad : (left ?? 10) <= 2 ? .warn : .good
        let iconColor: Color = !acct.isSessionOK ? Color.polyBad : isDefault ? Color.polyButton : Color(hex: "52525B")

        return HStack(spacing: 12) {
            IconBadge(systemName: "person.fill", color: iconColor)
            VStack(alignment: .leading, spacing: 4) {
                Text(acct.displayName).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(acct.subtitle).font(.system(size: 12.5)).foregroundStyle(Color.polyMuted).lineLimit(1)
                HStack(spacing: 6) {
                    if isDefault { QuotaPill(text: "Default", tone: .accent) }
                    if !acct.isSessionOK { QuotaPill(text: "Needs sign-in", tone: .bad) }
                    if !acct.isFreeEffective {
                        QuotaPill(text: "Paid", tone: .good)
                    } else if let left {
                        QuotaPill(text: "\(left)/\(maxN) free", tone: tone)
                    } else {
                        QuotaPill(text: "Unchecked", tone: .neutral)
                    }
                    if appCount > 0 {
                        QuotaPill(text: "\(appCount) app\(appCount == 1 ? "" : "s")", tone: .neutral)
                    }
                }
                if acct.isFreeEffective, let left {
                    QuotaBar(fraction: Double(left) / Double(max(1, maxN)), tone: tone, height: 4)
                        .frame(maxWidth: 160)
                        .padding(.top, 2)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.polyMuted)
        }
        .padding(14)
    }
}

struct AddAccountSheet: View {
    @EnvironmentObject private var model: StoreModel
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var teamID = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                VStack(spacing: 0) {
                    TextField("Apple ID email", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(14)
                    Divider().background(Color.polyLine)
                    SecureField("Password", text: $password)
                        .padding(14)
                    Divider().background(Color.polyLine)
                    TextField("Team ID (optional, auto-detected on sign-in)", text: $teamID)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .padding(14)
                }
                .oledCard()

                Text("Passwords never leave the device. Only Apple session tokens are kept in the iOS Keychain.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.polyMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)

                Button("Add Account") {
                    let cleanEmail = email.trimmingCharacters(in: .whitespaces)
                    guard !cleanEmail.isEmpty, !password.isEmpty else {
                        model.showToast("Enter email and password.", isError: true)
                        return
                    }
                    let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased()
                    let acct = AppleAccount(
                        id: model.accounts.isEmpty ? "" : String(id),
                        email: cleanEmail,
                        teamID: teamID.isEmpty ? "PENDING" : teamID,
                        isFree: true,
                        quota: AccountQuota(used: nil, max: 10, free: true, sessionOK: true)
                    )
                    model.addDemoOrImportedAccount(acct)
                    model.showToast("Account added to pool.")
                    dismiss()
                }
                .buttonStyle(PolyButtonStyle(variant: .primary))

                Spacer()
            }
            .padding(18)
            .background(Color.polyBG)
            .navigationTitle("Add Apple ID")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }.foregroundStyle(Color.polyAccent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
