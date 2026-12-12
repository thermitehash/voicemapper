import SwiftUI
import SwiftData
import Charts

struct HistoryView: View {
    @Environment(SessionRecorder.self) private var recorder
    @Query(sort: \PracticeSession.start, order: .reverse) private var allSessions: [PracticeSession]
    @Query(sort: \ExerciseResult.date) private var results: [ExerciseResult]
    @AppStorage("historyPeriod") private var periodRaw = HistoryPeriod.week.rawValue

    private var period: HistoryPeriod { HistoryPeriod(rawValue: periodRaw) ?? .week }

    var body: some View {
        NavigationStack {
            let sessions = HeatmapBinner.sessions(allSessions, in: period)
            let listed = HeatmapBinner.sessions(allSessions, in: period, includeSick: true)
            let markers = stageMarkers(for: sessions)
            // A List (not a ScrollView) so session rows can be swiped to delete.
            List {
                Group {
                    Picker("Period", selection: $periodRaw) {
                        ForEach(HistoryPeriod.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)

                    if listed.count > sessions.count {
                        Label("\(listed.count - sessions.count) sick-day session\(listed.count - sessions.count == 1 ? "" : "s") left out of the charts and heat map.",
                              systemImage: "cup.and.saucer")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if sessions.isEmpty && listed.isEmpty {
                        ContentUnavailableView("No sessions yet",
                                               systemImage: "chart.xyaxis.line",
                                               description: Text(regional: allSessions.isEmpty
                                                    ? "Practise on the Live tab and your sessions will appear here." // regional
                                                    : "Nothing recorded in this period. Try a longer one."))
                    } else if !sessions.isEmpty {
                        heatMap(sessions)
                        chart("Median pitch (Hz)", sessions: sessions, markers: markers) { $0.medianHz }
                        chart("Resonance score", sessions: sessions.filter { $0.medianResonance != nil },
                              markers: markers) { $0.medianResonance ?? 0 }
                        weightChart(sessions.filter { $0.quality != nil })
                    }
                }
                .listRowSeparator(.hidden)
                .padding(.vertical, 6)

                if !listed.isEmpty { sessionList(listed) }
            }
            .listStyle(.plain)
            .navigationTitle("History")
        }
    }

    private func heatMap(_ sessions: [PracticeSession]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Time spent").font(.headline)
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemBackground))
                ZoneField().opacity(0.5)
                HeatmapLayer(cells: HeatmapBinner.cells(from: sessions))
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Heat map of time spent at each pitch and resonance")
            HStack {
                Text("Darker"); Spacer(); Text("Brighter")
            }
            .font(.caption).foregroundStyle(.secondary)
            Text("Orange shows where you spent voiced time; stronger means longer. Up is higher pitch.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Sessions in date order, each with its stretch between long breaks
    /// (docs/LONG_BREAKS.md).
    private func segmented(_ sessions: [PracticeSession]) -> [(session: PracticeSession, segment: Int)] {
        let sorted = sessions.sorted { $0.start < $1.start }
        return Array(zip(sorted, LongBreak.segments(sorted.map(\.start)))).map { (session: $0.0, segment: $0.1) }
    }

    /// Stage changes inside the charts' date span (docs/PROGRESSION.md).
    private func stageMarkers(for sessions: [PracticeSession]) -> [Progression.StageChange] {
        guard let first = sessions.map(\.start).min(), let last = sessions.map(\.start).max() else { return [] }
        return Progression.stageChanges(results).filter { $0.date >= first && $0.date <= last }
    }

    private func chart(_ title: String, sessions: [PracticeSession], markers: [Progression.StageChange] = [],
                       value: @escaping (PracticeSession) -> Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            if sessions.count < 2 {
                Text("Needs at least two sessions.").font(.caption).foregroundStyle(.secondary)
            } else {
                let points = segmented(sessions)
                Chart {
                    ForEach(points, id: \.session.start) { p in
                        // A new series after a long break leaves a gap in
                        // the line instead of a slope across the time away.
                        LineMark(x: .value("Date", p.session.start), y: .value(title, value(p.session)),
                                 series: .value("Stretch", p.segment))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Date", p.session.start), y: .value(title, value(p.session)))
                    }
                    ForEach(markers) { m in
                        RuleMark(x: .value("Stage", m.date))
                            .foregroundStyle(.secondary.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .annotation(position: .top, alignment: .leading) {
                                Text("Stage \(m.stage.rawValue)").font(.caption2).foregroundStyle(.secondary)
                            }
                            .accessibilityLabel("Moved to stage \(m.stage.rawValue), \(m.stage.title)")
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 140)
                if !markers.isEmpty {
                    Text("Dashed lines mark when you moved to a new stage.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Session medians of vocal weight on a fixed lighter … heavier scale.
    private func weightChart(_ sessions: [PracticeSession]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Vocal weight").font(.headline)
            if sessions.count < 2 {
                Text("Needs at least two sessions.").font(.caption).foregroundStyle(.secondary)
            } else {
                Chart(segmented(sessions), id: \.session.start) { p in
                    let w = p.session.quality?.weight ?? 0
                    LineMark(x: .value("Date", p.session.start), y: .value("Weight", w),
                             series: .value("Stretch", p.segment))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Date", p.session.start), y: .value("Weight", w))
                }
                .chartYScale(domain: 0...1)
                .chartYAxis {
                    AxisMarks(values: [0, 0.5, 1]) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            switch value.as(Double.self) {
                            case 0: Text("lighter")
                            case 1: Text("heavier")
                            default: Text("")
                            }
                        }
                    }
                }
                .frame(height: 140)
                .accessibilityLabel("Vocal weight per session, from lighter to heavier")
            }
            Text("Neither end is better: lighter or heavier is your choice.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func sessionList(_ sessions: [PracticeSession]) -> some View {
        Section {
            ForEach(sessions) { s in
                let blend = VoicePerception.blend(of: s.cells)
                HStack {
                    // How the whole session typically reads, in the grid's
                    // zone colours: blue masculine, purple androgynous, pink feminine.
                    RoundedRectangle(cornerRadius: 3)
                        .fill(blend.map(VoicePerception.color) ?? Color.secondary.opacity(0.3))
                        .frame(width: 8, height: 28)
                        .accessibilityLabel(blend.map(VoicePerception.description) ?? "No resonance data")
                    Text(s.start.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                    if s.sick {
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.caption).foregroundStyle(.blue)
                            .accessibilityLabel("Sick day")
                    }
                    if (s.noisyShare ?? 0) >= SessionRecorder.noisyPromptShare {
                        Image(systemName: "speaker.wave.3.fill")
                            .font(.caption).foregroundStyle(.orange)
                            .accessibilityLabel("Noisy")
                    }
                    Spacer()
                    Text("\(max(1, Int((s.duration / 60).rounded()))) min")
                    Text(Note(frequency: s.medianHz).name).frame(width: 44, alignment: .trailing)
                    Text(s.medianResonance.map { "\(Int($0.rounded()))" } ?? "–")
                        .frame(width: 30, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit()
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { recorder.delete(s) }
                }
                .swipeActions(edge: .leading) {
                    Button(s.sick ? "Not sick" : "Sick day", systemImage: "cup.and.saucer") {
                        recorder.setSick(s, !s.sick)
                    }
                    .tint(.blue)
                }
            }
        } header: {
            Text("Sessions").font(.headline).foregroundStyle(.primary)
        } footer: {
            // Text(regional:) takes a String, so the icon goes in the outer Text.
            Text("\(Text(regional: "The colour stripe shows how the whole session typically reads, using every pitch and resonance moment: blue masculine, purple androgynous, pink feminine, with shades in between. It's a typical-listener estimate, not a verdict. Columns: date, length, median note, resonance score. Swipe left on a session to delete it.")) \(Image(systemName: "speaker.wave.3.fill")) marks a noisy session. \(Image(systemName: "cup.and.saucer.fill")) marks a sick day, left out of the charts and your stage; swipe right to mark or unmark one.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
