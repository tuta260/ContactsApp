import SwiftData
import SwiftUI

struct BucketsView: View {
    @Query(sort: \Bucket.sortOrder) private var buckets: [Bucket]

    var body: some View {
        NavigationStack {
            List(buckets) { bucket in
                NavigationLink {
                    BucketEditor(bucket: bucket)
                } label: {
                    HStack {
                        Text(bucket.emoji).font(.title2)
                        VStack(alignment: .leading) {
                            Text(bucket.name).font(.headline)
                            Text("Every \(bucket.cadenceDays) days · \(bucket.trackedCount) people")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Buckets")
        }
    }
}

private struct BucketEditor: View {
    @Bindable var bucket: Bucket
    @State private var keywordText = ""

    var body: some View {
        Form {
            Section("Name") {
                TextField("Emoji", text: $bucket.emoji)
                TextField("Name", text: $bucket.name)
            }
            Section("Check in") {
                Stepper("Every \(bucket.cadenceDays) days", value: $bucket.cadenceDays, in: 1...365)
            }
            Section {
                TextEditor(text: $bucket.messageTemplate)
                    .frame(minHeight: 100)
            } header: {
                Text("Message template")
            } footer: {
                Text("{firstName} is replaced with the person's first name.")
            }
            Section {
                TextField("e.g. stanford, campus", text: $keywordText)
            } header: {
                Text("Voice keywords")
            } footer: {
                Text("Saying any of these while sorting picks this bucket. Separate with commas.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle(bucket.name)
        .onAppear { keywordText = bucket.keywords.joined(separator: ", ") }
        .onChange(of: keywordText) { _, text in
            bucket.keywords = text
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { !$0.isEmpty }
        }
    }
}
