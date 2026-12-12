import QtCore
import QtQml

QtObject {
    id: root

    property string profileId: ""
    property var service: null
    property alias settingsLocation: storage.location
    property var pendingSubmission: null
    readonly property bool busy: pendingSubmission !== null
    signal submissionFinished(string profileId, string kind, string reference, bool ok, string message)

    readonly property Settings storage: Settings {
        id: storage
        // The former FeedbackRequests/draftsJson has no owner and is never imported.
        category: "FeedbackRequestDrafts"
    }

    function key(profile, kind) {
        return profile + "/" + kind
    }

    function readFromProfile(profile, kind) {
        if (!profile)
            return null
        const stored = storage.value(key(profile, kind), "")
        if (!stored)
            return null
        try {
            const draft = JSON.parse(stored)
            return draft && draft.values && typeof draft.values === "object" ? draft : null
        } catch (error) {
            return null
        }
    }

    function readDraft(kind) {
        return readFromProfile(profileId, kind)
    }

    function writeDraft(kind, draft) {
        if (profileId)
            storage.setValue(key(profileId, kind), draft ? JSON.stringify(draft) : "")
    }

    function submit(kind, payload) {
        if (!profileId || !service || busy)
            return false
        pendingSubmission = {profileId: profileId, kind: kind, reference: payload.reference}
        service.submit(kind, payload)
        return true
    }

    readonly property Connections transport: Connections {
        target: root.service

        function onSubmissionFinished(ok, message) {
            const request = root.pendingSubmission
            if (!request)
                return
            root.pendingSubmission = null
            if (ok) {
                const draft = root.readFromProfile(request.profileId, request.kind)
                if (draft && draft.reference === request.reference)
                    storage.setValue(root.key(request.profileId, request.kind), "")
            }
            root.submissionFinished(request.profileId, request.kind, request.reference, ok, message)
        }
    }
}
