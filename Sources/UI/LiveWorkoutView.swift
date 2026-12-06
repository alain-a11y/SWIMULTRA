import Charts
import SwiftUI

struct LiveWorkoutView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @EnvironmentObject private var archive: LocalStore
    @FocusState private var crownFocused: Bool
    private var accent: Color { SwimTheme.accent(archive.settings.accent) }
    private var crownBinding: Binding<Double> {
        switch workout.panel {
        case .metrics: return $workout.crownPosition
        case .confirmEnd, .confirmDiscard, .review: return $workout.confirmChoice
        case .drillDistance: return $workout.drillMeters
        case .effort: return $workout.effort
        }
    }
    private var crownMaximum: Double {
        switch workout.panel { case .metrics: return Double(workout.lastPage); case .confirmEnd: return 2; case .confirmDiscard, .review: return 1; case .effort: return 10; case .drillDistance: return 5000 }
    }
    private var crownStep: Double { workout.panel == .drillDistance ? workout.mode.poolLength ?? 25 : 1 }
    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 5) {
                HStack {
                    Text([.effort, .review].contains(workout.panel) ? "FIN" : workout.status == .paused ? "PAUSE" : workout.engine.isDrill ? "DRILL" : (workout.coldSession ? "FROID · " : "") + workout.mode.shortTitle.uppercased())
                        .foregroundStyle(workout.status == .paused ? SwimTheme.orange : accent)
                    Spacer()
                    Text(workout.now, style: .time).foregroundStyle(.white.opacity(0.5))
                }.font(.system(size: 10, weight: .semibold)).lineLimit(1)
                if workout.panel == .effort { effortPanel }
                else if workout.panel == .review { reviewPanel }
                else if workout.panel == .confirmEnd { endPanel }
                else if workout.panel == .confirmDiscard { discardPanel }
                else if workout.panel == .drillDistance { drillPanel }
                else {
                    Group {
                        switch workout.currentPage {
                        case .main:
                            if workout.status == .paused { pausePanel }
                            else if workout.engine.isFreeRest { freeRestPanel }
                            else if workout.engine.phase == .resting { restPanel }
                            else if workout.engine.phase == .complete { completePanel }
                            else if workout.engine.isStructured { structuredPanel }
                            else { essentialPanel }
                        case .technique: techniquePanel
                        case .heart: physiologyPanel
                        case .environment: EnvironmentPanel(water: workout.water, route: workout.route)
                        case .next: commandPanel(title: workout.engine.isDrill ? "Fin du drill" : "Exo suivant", image: "forward.end.fill", color: SwimTheme.cyan, detail: nextExerciseDetail)
                        case .pause: commandPanel(title: workout.status == .paused ? "Reprendre" : "Pause", image: workout.status == .paused ? "play.fill" : "pause.fill", color: SwimTheme.orange)
                        case .drill: commandPanel(title: workout.engine.isDrill ? "Fin du drill" : "Drill", image: "figure.pool.swim", color: SwimTheme.purple, detail: workout.engine.isDrill ? "Puis saisie de la distance" : "Temps mesuré, distance saisie à la fin")
                        case .end: commandPanel(title: "Terminer", image: "stop.fill", color: .red)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    HStack(spacing: 5) {
                        ForEach(0...workout.lastPage, id: \.self) { index in
                            Circle().fill(index == workout.selectedPage ? accent : .white.opacity(0.22)).frame(width: 4, height: 4)
                        }
                    }.padding(.top, 1)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, max(24, geometry.safeAreaInsets.top))
            .padding(.bottom, 13)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
        .focusable()
        .focused($crownFocused)
        .digitalCrownRotation(crownBinding, from: 0, through: crownMaximum, by: crownStep, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
        .onAppear { crownFocused = true }
        .onChange(of: workout.panel) { _, _ in crownFocused = true }
    }
    private func pairedMetric(_ title: String, primary: String, secondary: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: -1) {
            Eyebrow(title: title)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                MetricNumber(value: primary, color: color, size: 32)
                Text("/ \(secondary)").font(.system(size: 16, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(.white.opacity(0.4)).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
            }
        }
    }
    /// Séance libre : grille sans légende, exercice à gauche, séance à droite.
    /// Distance · Temps · Allure /100 · Repos | FC
    private var essentialPanel: some View {
        let rest = workout.restDisplay
        return Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 0) {
            GridRow {
                gridValue(SwimFormat.meters(workout.exerciseMeters), unit: "m", color: .white)
                gridValue(SwimFormat.meters(workout.displayedMeters ?? 0), unit: "m", color: .white.opacity(0.55))
            }
            GridRow {
                gridValue(SwimFormat.time(workout.engine.exerciseSeconds(at: workout.elapsed)), color: accent)
                gridValue(SwimFormat.time(workout.elapsed), color: accent.opacity(0.55))
            }
            GridRow {
                gridValue(SwimFormat.pace(workout.exercisePace), unit: "/100", color: SwimTheme.cyan)
                gridValue(SwimFormat.pace(workout.sessionPace), unit: "/100", color: SwimTheme.cyan.opacity(0.55))
            }
            GridRow {
                gridValue(SwimFormat.time(rest.seconds), color: rest.live ? SwimTheme.orange : SwimTheme.orange.opacity(0.55))
                gridValue(SwimFormat.number(workout.currentHR), unit: "♥", color: SwimTheme.pink)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func gridValue(_ value: String, unit: String? = nil, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            MetricNumber(value: value, color: color, size: 31)
            if let unit { Text(unit).font(.system(size: 11, weight: .semibold)).foregroundStyle(color.opacity(0.8)) }
        }.frame(maxWidth: .infinity, alignment: .leading).lineLimit(1).minimumScaleFactor(0.6)
    }
    /// Ligne « total » des écrans de repos.
    private var totalsLine: some View {
        HStack {
            Text("\(SwimFormat.meters(workout.displayedMeters ?? 0)) m").foregroundStyle(.white)
            Spacer()
            Text(SwimFormat.time(workout.elapsed)).foregroundStyle(accent)
        }.font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit().padding(.horizontal, 4)
    }
    private var nextExerciseDetail: String {
        if workout.engine.isStructured {
            return workout.engine.phase == .complete ? "Programme terminé" : "Saute la fin de « \(workout.engine.exerciseTitle) »"
        }
        return workout.engine.isFreeRest ? "Démarre l’exercice \(workout.engine.exerciseNumber + 1)" : "Clôt l’exercice \(workout.engine.exerciseNumber) et passe au repos"
    }
    private var structuredPanel: some View {
        VStack(spacing: 4) {
            if let step = workout.engine.current {
                Text(step.block.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                ZStack {
                    Circle().stroke(.white.opacity(0.09), lineWidth: 5)
                    Circle().trim(from: 0, to: min(1, workout.engine.splitMeters(at: workout.rawMeters ?? 0) / Double(max(1, step.block.distance))))
                        .stroke(SwimTheme.orange, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Eyebrow(title: "\(step.block.distance) m")
                        MetricNumber(value: SwimFormat.time(workout.engine.splitSeconds(at: workout.elapsed)), color: accent, size: 36)
                        Text("Rép. \(step.repetition)/\(step.block.repetitions)").font(.system(size: 12, weight: .semibold)).foregroundStyle(SwimTheme.orange)
                    }
                }.frame(width: 118, height: 118)
                HStack {
                    Text("Exo \(SwimFormat.meters(workout.exerciseMeters)) m · \(SwimFormat.time(workout.engine.exerciseSeconds(at: workout.elapsed)))").foregroundStyle(.white)
                    Spacer()
                    Text("\(SwimFormat.pace(workout.exercisePace))/100").foregroundStyle(SwimTheme.cyan)
                }.font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                HStack {
                    Text("Total \(SwimFormat.meters(workout.displayedMeters ?? 0)) m").foregroundStyle(.secondary)
                    Spacer()
                    Text("♥ \(SwimFormat.number(workout.currentHR))").foregroundStyle(SwimTheme.pink)
                }.font(.system(size: 11, weight: .semibold)).monospacedDigit()
                Button(workout.engine.isDrill ? "Action · fin du drill" : "Action · fin de répétition") { workout.markRepetition() }.buttonStyle(.plain).font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
    }
    private var restPanel: some View {
        VStack(spacing: 2) {
            Eyebrow(title: "Récupération", color: SwimTheme.orange)
            MetricNumber(value: String(Int(ceil(workout.restRemaining))), size: 64)
            Text("secondes avant départ").font(.system(size: 10)).foregroundStyle(.secondary)
            totalsLine
            Text("♥ \(SwimFormat.number(workout.currentHR)) bpm").font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(SwimTheme.pink).padding(.top, 5)
            Button("Partir maintenant") { workout.markRepetition() }.buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(accent).padding(.top, 5)
        }
    }
    /// Séance libre : repos entre deux exercices. Le même bouton Action lance l'exercice suivant.
    private var freeRestPanel: some View {
        VStack(spacing: 3) {
            Eyebrow(title: "Repos", color: SwimTheme.orange)
            MetricNumber(value: SwimFormat.time(workout.engine.freeRestSeconds(at: workout.elapsed)), color: SwimTheme.orange, size: 52)
            totalsLine
            if let last = workout.engine.splits.last {
                Text("\(last.kind == .drill ? "Drill" : "Exo \(last.exercise ?? workout.engine.exerciseNumber)") · \(SwimFormat.meters(last.meters)) m · \(SwimFormat.time(last.seconds))")
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                if let pace = last.pace { Text("\(SwimFormat.pace(pace)) /100 m\(last.paceIsDetected ? " en nage" : "")").font(.system(size: 11)).foregroundStyle(SwimTheme.cyan) }
            }
            Text("♥ \(SwimFormat.number(workout.currentHR)) bpm").font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(SwimTheme.pink).padding(.top, 2)
            Button("Action · exo suivant") { workout.markRepetition() }.buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(accent).padding(.top, 2)

        }
    }
    private var pausePanel: some View {
        VStack(spacing: 7) {
            Image(systemName: "pause.circle.fill").font(.system(size: 40)).foregroundStyle(SwimTheme.orange)
            MetricNumber(value: SwimFormat.time(workout.elapsed), color: accent, size: 34)
            Text("\(SwimFormat.meters(workout.displayedMeters ?? 0)) m").font(.system(size: 17, weight: .semibold))
            Button("Reprendre") { workout.resume() }.font(.system(size: 12))
            Text("Action + bouton latéral").font(.system(size: 9)).foregroundStyle(.secondary)
        }
    }
    private var completePanel: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle").font(.system(size: 42)).foregroundStyle(accent)
            Text("Programme terminé").font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center)
            MetricNumber(value: "\(SwimFormat.meters(workout.displayedMeters ?? 0)) m", size: 30)
            Button("Terminer la séance") { workout.showEndConfirmation() }.font(.system(size: 12))
            Text("Action pour confirmer la fin").font(.system(size: 9)).foregroundStyle(.secondary)
        }
    }
    /// Technique : exercice (en cours, ou celui qui vient de finir pendant le repos) / séance.
    private var techniquePanel: some View {
        let ex = workout.exerciseTechnique
        let total = workout.sessionTechnique
        return VStack(spacing: 4) {
            HStack { Eyebrow(title: "Exo"); Spacer(); Eyebrow(title: "Total") }
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 2) {
                GridRow { techCell("Mouvements", SwimFormat.number(workout.exerciseStrokes), accent); techCell("Mouvements", SwimFormat.number(workout.strokes ?? 0), accent.opacity(0.6)) }
                GridRow { techCell("Longueurs", "\(ex.lengths)", .white); techCell("Longueurs", "\(total.lengths)", .white.opacity(0.6)) }
                GridRow { techCell("SWOLF", SwimFormat.number(workout.exerciseSwolf), SwimTheme.cyan); techCell("SWOLF moy.", SwimFormat.number(workout.sessionSwolf), SwimTheme.cyan.opacity(0.6)) }
            }
            if workout.mode.poolLength == nil { Text("SWOLF et longueurs : bassin uniquement").font(.system(size: 9)).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func techCell(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: -2) {
            Text(title).font(.system(size: 9)).foregroundStyle(.secondary)
            MetricNumber(value: value, color: color, size: 28)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var physiologyPanel: some View {
        VStack(spacing: 6) {
            Eyebrow(title: "Fréquence cardiaque")
            MetricNumber(value: SwimFormat.number(workout.currentHR), color: SwimTheme.pink, size: 54)
            HStack {
                VStack { Eyebrow(title: "Moy."); MetricNumber(value: SwimFormat.number(workout.meanHeartRate), size: 26) }
                Spacer()
                VStack { Eyebrow(title: "Max."); MetricNumber(value: SwimFormat.number(workout.maximumHeartRate), size: 26) }
                Spacer()
                VStack { Eyebrow(title: "Kcal"); MetricNumber(value: SwimFormat.number(workout.energy), color: accent, size: 26) }
            }
            if workout.currentHR == nil { Text("Mesure récente indisponible").font(.system(size: 10)).foregroundStyle(.secondary) }
        }
    }
    private func commandPanel(title: String, image: String, color: Color, detail: String? = nil) -> some View {
        VStack(spacing: 8) {
            Image(systemName: image).font(.system(size: 40)).foregroundStyle(color)
            Text(title).font(.system(size: 24, weight: .semibold, design: .rounded))
            if let detail { Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2) }
            Button("Action · valider") { workout.primaryAction() }.font(.system(size: 13)).tint(color)
            Text("Couronne : changer de commande").font(.system(size: 9)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
    private var endChoice: Int { Int(workout.confirmChoice.rounded()) }
    private var endPanel: some View {
        VStack(spacing: 6) {
            Text("Fin de séance").font(.system(size: 16, weight: .semibold))
            Text("\(SwimFormat.meters(workout.displayedMeters ?? 0)) m · \(SwimFormat.time(workout.elapsed))").font(.system(size: 12)).foregroundStyle(.secondary)
            Button { workout.requestFinish() } label: {
                Text("Terminer").frame(maxWidth: .infinity).padding(.vertical, 3)
            }.tint(endChoice == 0 ? .red : .gray)
            Button { workout.cancelEnd() } label: {
                Text("Continuer").frame(maxWidth: .infinity).padding(.vertical, 3)
            }.tint(endChoice == 1 ? accent : .gray)
            Button(role: .destructive) { workout.askDiscard() } label: {
                Text("Abandonner").frame(maxWidth: .infinity).padding(.vertical, 3)
            }.tint(endChoice == 2 ? .orange : .gray)
            Text("Couronne : choisir · Action : valider").font(.system(size: 9)).foregroundStyle(.secondary)
        }.font(.system(size: 13, weight: .semibold)).frame(maxHeight: .infinity)
    }
    private var effortValue: Int { Int(workout.effort.rounded()) }
    private func effortColor(_ value: Int) -> Color {
        switch value { case ...3: return .green; case 4...6: return .yellow; case 7...8: return SwimTheme.orange; default: return .red }
    }
    /// Effort 0–10, comme l'app Exercice d'Apple : alimente la Charge d'entraînement.
    private var effortPanel: some View {
        VStack(spacing: 6) {
            Eyebrow(title: "Effort de la séance")
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(1...10, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2).fill(i <= effortValue ? effortColor(i) : .white.opacity(0.15)).frame(height: 8 + CGFloat(i) * 3)
                }
            }.frame(height: 40)
            MetricNumber(value: "\(effortValue)", color: effortColor(effortValue), size: 54)
            Text(EffortScale.label(effortValue)).font(.system(size: 15, weight: .semibold)).foregroundStyle(effortColor(effortValue))
            Button("Valider") { workout.primaryAction() }.font(.system(size: 13, weight: .semibold)).tint(effortColor(effortValue))
            Text("Couronne : régler · Action : valider").font(.system(size: 9)).foregroundStyle(.secondary)
        }.frame(maxHeight: .infinity)
    }
    /// Récapitulatif avant enregistrement : rien n'est sauvegardé tant qu'on n'a pas choisi Terminer.
    private var reviewPanel: some View {
        VStack(spacing: 3) {
            MetricNumber(value: "\(SwimFormat.meters(workout.displayedMeters ?? 0)) m", color: accent, size: 34)
            ValueRow(title: "Durée", value: SwimFormat.time(workout.elapsed))
            ValueRow(title: "Allure /100", value: SwimFormat.pace(workout.sessionPace), color: SwimTheme.cyan)
            ValueRow(title: "FC moy. / max.", value: "\(SwimFormat.number(workout.meanHeartRate)) / \(SwimFormat.number(workout.maximumHeartRate))", color: SwimTheme.pink)
            ValueRow(title: "Effort", value: "\(effortValue) · \(EffortScale.label(effortValue))", color: effortColor(effortValue))
            HStack(spacing: 6) {
                Button { workout.saveAndClose() } label: { Text("Terminer").frame(maxWidth: .infinity) }.tint(endChoice == 0 ? .red : .gray)
                Button { workout.resumeFromReview() } label: { Text("Reprendre").frame(maxWidth: .infinity) }.tint(endChoice == 1 ? accent : .gray)
            }.font(.system(size: 13, weight: .semibold)).padding(.top, 2)
        }.frame(maxHeight: .infinity)
    }
    private var discardPanel: some View {
        VStack(spacing: 7) {
            Image(systemName: "trash").font(.system(size: 26)).foregroundStyle(.red)
            Text("Abandonner la séance ?").font(.system(size: 16, weight: .semibold)).multilineTextAlignment(.center)
            Text("Rien ne sera enregistré, ni ici ni dans Santé.").font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { workout.confirmChoice = 0; workout.primaryAction() } label: {
                Text("Retour").frame(maxWidth: .infinity).padding(.vertical, 3)
            }.tint(endChoice == 0 ? accent : .gray)
            Button(role: .destructive) { workout.discardWorkout() } label: {
                Text("Supprimer").frame(maxWidth: .infinity).padding(.vertical, 3)
            }.tint(endChoice == 1 ? .red : .gray)
        }.font(.system(size: 13, weight: .semibold)).frame(maxHeight: .infinity)
    }
    private var drillPanel: some View {
        VStack(spacing: 6) {
            Eyebrow(title: "Fin du drill · \(SwimFormat.time(workout.drillSeconds))", color: SwimTheme.purple)
            MetricNumber(value: SwimFormat.meters(workout.drillMeters), size: 62)
            Text("mètres · distance à confirmer").font(.system(size: 10)).foregroundStyle(.secondary)
            HStack {
                Button("−") { workout.drillMeters = max(0, workout.drillMeters - crownStep) }
                Button("+") { workout.drillMeters = min(5000, workout.drillMeters + crownStep) }
            }
            Button("Confirmer") { workout.primaryAction() }.tint(SwimTheme.purple)
            Text("Couronne : distance · Action : valider").font(.system(size: 9)).foregroundStyle(.secondary)
        }.frame(maxHeight: .infinity)
    }
}

struct EnvironmentPanel: View {
    @EnvironmentObject private var workout: WorkoutManager
    @EnvironmentObject private var archive: LocalStore
    @ObservedObject var water: WaterSensor
    @ObservedObject var route: RouteRecorder
    /// Au plus ~90 points pour garder le graphique fluide.
    private var points: [TemperatureSample] {
        let all = water.samples
        guard all.count > 90 else { return all }
        let step = Double(all.count) / 90
        return (0..<90).map { all[Int(Double($0) * step)] } + [all[all.count - 1]]
    }
    var body: some View {
        VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                MetricNumber(value: water.latest.map { String(format: "%.1f°", $0.celsius) } ?? "—", color: SwimTheme.cyan.opacity(water.current(at: workout.now) == nil ? 0.7 : 1), size: 44)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Eyebrow(title: "Eau")
                    if let sample = water.current(at: workout.now) {
                        Text(String(format: "±%.1f °C", sample.uncertainty)).font(.system(size: 9)).foregroundStyle(.secondary)
                    } else if let latest = water.latest {
                        Text("il y a \(SwimFormat.time(max(0, workout.now.timeIntervalSince(latest.date))))").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                    if let low = water.samples.map(\.celsius).min() { Text(String(format: "min %.1f°", low)).font(.system(size: 9)).foregroundStyle(SwimTheme.cyan) }
                }
            }
            if points.count > 1 {
                Chart(points, id: \.date) { sample in
                    LineMark(x: .value("Heure", sample.date), y: .value("°C", sample.celsius))
                        .foregroundStyle(SwimTheme.cyan).interpolationMethod(.monotone)
                }
                .chartXAxis(.hidden)
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in AxisValueLabel().font(.system(size: 8)) } }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 70)
            } else {
                Text(water.latest == nil ? water.status : "Le graphique apparaît après quelques mesures").font(.system(size: 9)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(height: 70)
            }
            if workout.reminderMinutes > 0 {
                Text(workout.reminderFired ? "RAPPEL ATTEINT · \(SwimFormat.time(workout.totalWallTime))" : "Rappel \(workout.reminderMinutes) min · \(SwimFormat.time(workout.totalWallTime))").font(.system(size: 10, weight: .semibold)).foregroundStyle(SwimTheme.orange)
            } else if workout.mode == .openWater, let location = route.latest, abs(location.timestamp.timeIntervalSince(workout.now)) < 30, location.speed >= 0 {
                Text(String(format: "%.1f km/h · GPS", location.speed * 3.6)).font(.system(size: 11, weight: .medium))
            }
        }
    }
}
