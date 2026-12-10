import Foundation
import Testing
@testable import Rapporteur

extension NetworkStubbed {
    @MainActor @Suite struct StoreTests {
        let fileURL = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/store.json")
        let keychain = Keychain(service: "com.krisnorthfield.rapporteur.tests")
        let issue = PendingIssue(repositoryFullName: "octo/app", title: "Crash", body: "", labels: [])
        let created = #"{"number":7,"html_url":"https://github.com/octo/app/issues/7"}"#

        init() {
            keychain.saveToken("t")
        }

        func store(answer: @escaping (URLRequest) throws -> (Int, String)) -> Store {
            Store(client: StubURLProtocol.client(answer: answer), keychain: keychain, fileURL: fileURL)
        }

        @Test func removesAnIssueThatGitHubAccepted() async {
            let store = store { _ in (201, created) }
            await store.send(issue)
            #expect(store.outbox.isEmpty)
            #expect(store.lastCreatedIssue?.number == 7)
        }

        @Test func keepsAnIssueWhenThereIsNoConnectionAndSendsItLater() async {
            let offline = store { _ in throw URLError(.notConnectedToInternet) }
            await offline.send(issue)
            #expect(offline.outbox == [issue])

            let online = store { _ in (201, created) }
            #expect(online.outbox == [issue])
            await online.sendOutbox()
            #expect(online.outbox.isEmpty)
        }

        @Test func keepsAnIssueWhenGitHubHasAProblem() async {
            let store = store { _ in (503, "{}") }
            await store.send(issue)
            #expect(store.outbox == [issue])
        }

        @Test func marksARefusedIssueAndSendsTheNextOne() async {
            let store = store { request in
                request.url!.path.contains("octo/app") ? (410, #"{"message":"Issues are disabled for this repo"}"#) : (201, created)
            }
            await store.send(issue)
            await store.send(PendingIssue(repositoryFullName: "octo/other", title: "Second", body: "", labels: []))
            #expect(store.outbox.map(\.refusal) == ["Issues are disabled for this repo"])
            #expect(StubURLProtocol.requests.count == 2)
        }

        @Test func sendsARefusedIssueAgainOnRetry() async {
            nonisolated(unsafe) var refuse = true
            let store = store { _ in refuse ? (422, #"{"message":"Validation Failed"}"#) : (201, created) }
            await store.send(issue)
            refuse = false
            await store.retry(store.outbox[0])
            #expect(store.outbox.isEmpty)
        }

        @Test func signsOutAndKeepsTheOutboxWhenTheTokenIsNotValid() async {
            let store = store { _ in (401, #"{"message":"Bad credentials"}"#) }
            await store.send(issue)
            #expect(!store.isSignedIn)
            #expect(store.outbox == [issue])
            #expect(keychain.readToken() == nil)
        }

        @Test func savesFavouritesAndTheCurrentRepository() {
            let app = Repository(fullName: "octo/app", isPrivate: false, canPush: false)
            let library = Repository(fullName: "octo/lib", isPrivate: true, canPush: false)
            let first = store { _ in (200, "[]") }
            first.addFavourite(app)
            first.addFavourite(library)
            first.selectNeighbour(1)

            let second = store { _ in (200, "[]") }
            #expect(second.favourites == [app, library])
            #expect(second.currentRepository == library)
        }

        @Test func goesRoundAtTheEndsOfTheFavourites() {
            let store = store { _ in (200, "[]") }
            let app = Repository(fullName: "octo/app", isPrivate: false, canPush: false)
            let library = Repository(fullName: "octo/lib", isPrivate: false, canPush: false)
            store.addFavourite(app)
            store.addFavourite(library)
            store.selectNeighbour(-1)
            #expect(store.currentRepository == library)
            store.selectNeighbour(1)
            #expect(store.currentRepository == app)
        }

        @Test func loadsTheLabelsOfARepositoryWithPushAccess() async {
            let store = store { _ in (200, #"[{"name":"bug","color":"d73a4a"}]"#) }
            let app = Repository(fullName: "octo/app", isPrivate: false, canPush: true)
            store.addFavourite(app)
            await store.refreshLabels(of: app)
            #expect(store.labels["octo/app"] == [Label(name: "bug", color: "d73a4a")])
        }

        @Test func hidesALabelAndShowsItAgain() async {
            let first = store { _ in (200, #"[{"name":"bug","color":"d73a4a"},{"name":"idea","color":"a2eeef"}]"#) }
            let app = Repository(fullName: "octo/app", isPrivate: false, canPush: true)
            let bug = Label(name: "bug", color: "d73a4a")
            let idea = Label(name: "idea", color: "a2eeef")
            first.addFavourite(app)
            await first.refreshLabels(of: app)

            first.setLabel(bug, of: app, isShown: false)
            #expect(first.visibleLabels(of: app) == [idea])

            let second = store { _ in (200, "[]") }
            #expect(second.visibleLabels(of: app) == [idea])
            second.setLabel(bug, of: app, isShown: true)
            #expect(second.visibleLabels(of: app) == [bug, idea])
        }

        @Test func makesAndDeletesALabel() async throws {
            let store = store { request in
                request.httpMethod == "DELETE" ? (204, "") : (201, #"{"name":"idea","color":"a2eeef"}"#)
            }
            let app = Repository(fullName: "octo/app", isPrivate: false, canPush: true)
            let idea = Label(name: "idea", color: "a2eeef")

            try await store.createLabel(name: "idea", color: "a2eeef", in: app)
            #expect(store.labels["octo/app"] == [idea])

            store.setLabel(idea, of: app, isShown: false)
            try await store.deleteLabel(idea, in: app)
            #expect(store.labels["octo/app"] == [])
            #expect(store.hiddenLabels["octo/app"] == [])
        }

        @Test func keepsALabelThatGitHubDidNotDelete() async throws {
            let store = store { request in
                request.httpMethod == "DELETE" ? (404, #"{"message":"Not Found"}"#) : (201, #"{"name":"idea","color":"a2eeef"}"#)
            }
            let app = Repository(fullName: "octo/app", isPrivate: false, canPush: true)
            try await store.createLabel(name: "idea", color: "a2eeef", in: app)
            await #expect(throws: GitHubError.refused("Not Found")) {
                try await store.deleteLabel(Label(name: "idea", color: "a2eeef"), in: app)
            }
            #expect(store.labels["octo/app"]?.count == 1)
        }

        @Test func forgetsTheHiddenLabelsOfARemovedFavourite() {
            let store = store { _ in (200, "[]") }
            let app = Repository(fullName: "octo/app", isPrivate: false, canPush: false)
            store.addFavourite(app)
            store.setLabel(Label(name: "bug", color: "d73a4a"), of: app, isShown: false)
            store.removeFavourites(at: [0])
            #expect(store.hiddenLabels.isEmpty)
        }

        @Test func loadsAFileOfVersion1_0() throws {
            let saved = #"{"favourites":[{"fullName":"octo/app","isPrivate":false,"canPush":true}],"currentRepositoryName":"octo/app","labels":{},"outbox":[]}"#
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(saved.utf8).write(to: fileURL)
            let store = store { _ in (200, "[]") }
            #expect(store.favourites.map(\.fullName) == ["octo/app"])
            #expect(store.hiddenLabels.isEmpty)
        }
    }
}
