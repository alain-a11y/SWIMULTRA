import SwiftUI

struct PlansView: View {
    @EnvironmentObject private var archive: LocalStore
    var body: some View {
        List {
            NavigationLink { PlanEditorView(plan: SwimPlan()) } label: { Label("Nouveau programme", systemImage: "plus") }
            ForEach(archive.plans) { plan in
                NavigationLink { PlanEditorView(plan: plan) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(plan.name).font(.system(size: 14, weight: .semibold))
                        Text("\(plan.totalDistance) m · \(plan.blocks.count) blocs").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
            }.onDelete { offsets in
                let ids = offsets.map { archive.plans[$0].id }
                ids.forEach { archive.deletePlan($0) }
            }
        }.navigationTitle("Entraînements")
    }
}

struct PlanEditorView: View {
    @EnvironmentObject private var archive: LocalStore
    @EnvironmentObject private var workout: WorkoutManager
    @State var plan: SwimPlan
    @State private var mode: SwimMode = .pool25
    @State private var saved = false
    var body: some View {
        List {
            Section {
                TextField("Nom du programme", text: $plan.name)
                Picker("Bassin", selection: $mode) {
                    Text("25 m").tag(SwimMode.pool25)
                    Text("50 m").tag(SwimMode.pool50)
                }
            }
            Section("Blocs dans l’ordre") {
                ForEach($plan.blocks) { $block in
                    NavigationLink { BlockEditorView(block: $block) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(block.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(block.kind == .drill ? SwimTheme.purple : .white)
                            Text(block.description).font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                }.onDelete { plan.blocks.remove(atOffsets: $0) }
                Button { plan.blocks.append(SwimBlock(repetitions: 4, distance: 50, restRule: .fixed, restSeconds: 20)) } label: { Label("Ajouter un bloc", systemImage: "plus") }
            }
            Section {
                ValueRow(title: "Total prévu", value: "\(plan.totalDistance) m", color: SwimTheme.cyan)
                Button(saved ? "Programme enregistré ✓" : "Enregistrer le modèle") {
                    if plan.name.trimmingCharacters(in: .whitespaces).isEmpty { plan.name = "Ma séance" }
                    archive.savePlan(plan)
                    saved = archive.errorMessage == nil
                }.disabled(plan.blocks.isEmpty)
                Button { Task { await workout.start(mode: mode, plan: plan) } } label: { Label("Démarrer", systemImage: "play.fill") }.tint(SwimTheme.lime).disabled(plan.blocks.isEmpty || !distancesMatchPool)
                if !distancesMatchPool { Text("Chaque distance doit être un multiple de la longueur du bassin.").font(.caption2).foregroundStyle(.orange) }
                Text("Action termine chaque répétition. Les départs après repos sont automatiques. Pas de repos après la dernière répétition d’un bloc.").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Programme")
        .onAppear { mode = archive.settings.defaultMode == .openWater ? .pool25 : archive.settings.defaultMode }
        .onChange(of: plan) { _, _ in saved = false }
    }
    private var distancesMatchPool: Bool {
        let length = Int(mode.poolLength ?? 25)
        return plan.blocks.allSatisfy { $0.distance > 0 && $0.distance % length == 0 }
    }
}

struct BlockEditorView: View {
    @Binding var block: SwimBlock
    var body: some View {
        List {
            TextField("Nom", text: $block.title)
            Picker("Type", selection: $block.kind) {
                Text("Nage").tag(BlockKind.swim)
                Text("Drill").tag(BlockKind.drill)
            }
            IntegerAdjustment(title: "Répétitions", value: $block.repetitions, range: 1...99, step: 1, suffix: "")
            IntegerAdjustment(title: "Distance par rép.", value: $block.distance, range: 25...10000, step: 25, suffix: " m")
            Picker("Récupération", selection: $block.restRule) {
                Text("Repos fixe").tag(RestRule.fixed)
                Text("Départ à intervalle").tag(RestRule.sendOff)
            }
            IntegerAdjustment(title: block.restRule.title, value: $block.restSeconds, range: 0...3600, step: 5, suffix: " s")
            Text(block.restRule == .sendOff ? "Le temps nagé est déduit de l’intervalle. Si tu dépasses, la prochaine répétition démarre sans repos." : "Le repos commence quand tu termines la répétition.").font(.caption2).foregroundStyle(.secondary)
        }.navigationTitle("Bloc")
    }
}

struct IntegerAdjustment: View {
    var title: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    var step: Int
    var suffix: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Button { value = max(range.lowerBound, value - step) } label: { Image(systemName: "minus.circle.fill") }.buttonStyle(.plain).accessibilityLabel("Diminuer \(title)")
                Spacer()
                Text("\(value)\(suffix)").font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit()
                Spacer()
                Button { value = min(range.upperBound, value + step) } label: { Image(systemName: "plus.circle.fill") }.buttonStyle(.plain).accessibilityLabel("Augmenter \(title)")
            }.padding(.vertical, 4)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var archive: LocalStore
    @EnvironmentObject private var workout: WorkoutManager
    var body: some View {
        List {
            Section("Affichage") {
                Picker("Accent", selection: $archive.settings.accent) {
                    Text("Jaune").tag("lime"); Text("Cyan").tag("cyan"); Text("Vert").tag("green"); Text("Orange").tag("orange")
                }
                Picker("Fond", selection: $archive.settings.background) {
                    Text("Indigo").tag("indigo"); Text("Noir").tag("black"); Text("Marine").tag("navy")
                }
                Picker("Bassin par défaut", selection: $archive.settings.defaultMode) {
                    Text("25 m").tag(SwimMode.pool25); Text("50 m").tag(SwimMode.pool50)
                }
            }
            Section("Séance") {
                Toggle("Verrouillage eau", isOn: $archive.settings.waterLock)
                Toggle("Haptiques", isOn: $archive.settings.haptics)
                Toggle("Capteur température", isOn: $archive.settings.waterSensor)
                Text("La température est fournie pendant l’immersion sur une montre compatible. Aucun accès à une température ambiante de l’air.").font(.caption2).foregroundStyle(.secondary)
            }
            Section("Rappel personnel") {
                Toggle("Rappel de durée", isOn: $archive.settings.coldReminderEnabled)
                if archive.settings.coldReminderEnabled {
                    IntegerAdjustment(title: "Après le départ", value: $archive.settings.coldReminderMinutes, range: 0...180, step: 1, suffix: " min")
                    Text(archive.settings.coldReminderMinutes == 0 ? "Choisis une durée pour activer le rappel." : "Le compteur continue pendant les pauses.").font(.caption2).foregroundStyle(SwimTheme.orange)
                }
                Text("Ce rappel ne définit pas une durée sûre en eau froide et ne détecte pas l’hypothermie.").font(.caption2).foregroundStyle(.secondary)
            }
            Section("Pages en séance") {
                Toggle("Technique", isOn: $archive.settings.showTechnique)
                Toggle("Fréquence cardiaque", isOn: $archive.settings.showHeart)
                Toggle("Eau et GPS", isOn: $archive.settings.showEnvironment)
                Toggle("Exo suivant", isOn: $archive.settings.showNextPage)
                Toggle("Pause", isOn: $archive.settings.showPausePage)
                Toggle("Drill", isOn: $archive.settings.showDrillPage)
                Toggle("Masquer Exo suivant et Pause si lancé par le bouton Action", isOn: $archive.settings.autoHideWithAction)
                Text("L’écran principal et « Terminer » restent toujours affichés.").font(.caption2).foregroundStyle(.secondary)
            }
            Section("Santé et commandes") {
                Button("Autorisations Santé") {
                    Task {
                        do { try await workout.requestHealthAuthorization(); workout.message = "Les autorisations d’enregistrement ont été vérifiées. Les mesures autorisées en lecture apparaîtront pendant une séance." }
                        catch { workout.message = error.localizedDescription }
                    }
                }
                NavigationLink("Boutons et couronne") { ControlsHelpView() }
                Text("Données conservées sur la montre et entraînements enregistrés dans Santé. Aucun compte ni serveur SwimUltra.").font(.caption2).foregroundStyle(.secondary)
                Text("Version 0.4").font(.caption2).foregroundStyle(.secondary)
            }
        }.navigationTitle("Réglages")
    }
}
