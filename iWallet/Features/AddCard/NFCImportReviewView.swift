import SwiftUI

struct NFCImportSelection: Identifiable {
    let id = UUID()
    let records: [NFCImportContent]
}

struct NFCImportReviewView: View {
    let selection: NFCImportSelection
    let onConfirm: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedRecords: Set<NFCImportContent>

    init(selection: NFCImportSelection, onConfirm: @escaping (String) -> Void) {
        self.selection = selection
        self.onConfirm = onConfirm
        _selectedRecords = State(initialValue: Set(selection.records))
    }

    private var notes: String {
        selection.records.filter { selectedRecords.contains($0) }.map(\.value).joined(separator: "\n\n")
    }

    private var fitsInNotes: Bool { notes.utf8.count <= NFCImportPolicy.maximumNoteBytes }

    var body: some View {
        NavigationStack {
            ZStack {
                WalletBackdrop()
                Form {
                    Section {
                        ForEach(selection.records) { record in
                            Toggle(isOn: Binding(
                                get: { selectedRecords.contains(record) },
                                set: { checked in
                                    if checked { selectedRecords.insert(record) }
                                    else { selectedRecords.remove(record) }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Label {
                                        Text(record.label)
                                    } icon: {
                                        Image(systemName: record.symbol)
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    Text(verbatim: record.value)
                                        .font(.body)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    } footer: {
                        if fitsInNotes {
                            Text("Selected records will be copied to the new card’s Notes. You can edit them before saving.")
                        } else {
                            Text("Choose fewer records to fit in the card’s Notes.")
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Review NFC Tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue") {
                        onConfirm(notes)
                        dismiss()
                    }
                    .disabled(selectedRecords.isEmpty || !fitsInNotes)
                }
            }
        }
    }
}
