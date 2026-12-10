import OrganizerCore
import SwiftUI

struct ArtistReviewSheet: View {
    @EnvironmentObject var runner: RunController
    @State private var groups: [ArtistGroup]
    @State private var search = ""

    init(groups: [ArtistGroup]) {
        _groups = State(initialValue: groups)
    }

    private var visible: [Int] {
        let q = search.trimmed.lowercased()
        return groups.indices.filter { i in
            q.isEmpty || groups[i].variants.contains { $0.name.lowercased().contains(q) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("review.title")).font(.title2).bold()
            Text(L("review.text")).foregroundStyle(.secondary)
            HStack {
                TextField(L("review.search"), text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                Spacer()
                Button(L("review.all")) { for i in visible { groups[i].included = true } }
                Button(L("review.none")) { for i in visible { groups[i].included = false } }
            }
            List {
                ForEach(visible, id: \.self) { i in
                    GroupRow(group: $groups[i])
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            HStack {
                Button(L("review.skip")) { runner.resolveReview(nil) }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                let n = groups.filter(\.included).count
                Button(L("review.apply", n)) { runner.resolveReview(groups) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(n == 0)
            }
        }
        .padding(20)
        .frame(width: 760, height: 620)
    }
}

private struct GroupRow: View {
    @Binding var group: ArtistGroup

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: $group.included).toggleStyle(.checkbox).labelsHidden().padding(.top, 4)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    TextField("", text: $group.canonical)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 280)
                    Menu {
                        ForEach(group.variants, id: \.name) { v in
                            Button(v.name) { group.canonical = v.name }
                        }
                    } label: { Image(systemName: "chevron.down") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    if group.isFuzzy {
                        Text(L("review.fuzzy"))
                            .font(.caption).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.2)))
                    }
                    Spacer()
                    Text(L("review.uses", group.total)).font(.caption).foregroundStyle(.secondary)
                }
                Text(group.variants.map { "\($0.name) ×\($0.count)" }.joined(separator: "   "))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .opacity(group.included ? 1 : 0.6)
    }
}
