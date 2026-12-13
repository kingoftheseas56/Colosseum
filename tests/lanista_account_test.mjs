import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { runInNewContext } from 'node:vm'

const source = readFileSync(new URL('../qml/lanista/Account.js', import.meta.url), 'utf8')

function fixture() {
    const historyStatsLayer = { active: false, status: 0, item: null }
    const collectionsPanel = { showing: false, collectionId: '', pendingChanges: false }
    const loaders = []
    const shell = {}
    let medium = 'Home'
    const win = {
        shellEscapeState: () => shell,
        runtimeWorld: () => medium,
        switchWorldFromDockMap(world) {
            medium = world.charAt(0).toUpperCase() + world.slice(1)
            loaders.push({ mode: medium, status: 2, visible: true, item: null })
        },
        closeNamedCollectionsPage() { collectionsPanel.showing = false },
        openNamedCollectionsPage() { collectionsPanel.showing = true; collectionsPanel.collectionId = '' },
        openHistoryStatsPage() { historyStatsLayer.active = true; historyStatsLayer.status = 2 },
        closeHistoryStatsPage() { historyStatsLayer.active = false }
    }
    const context = {
        AccountController: {
            mode: 'localOnly', busy: false, onboardingRequired: false, accountFeaturesAvailable: true,
            syncState: 'inactive', restoreStage: 'none', username: 'private-user', avatarId: 'file:///private'
        },
        ProfilePreferences: { rememberSearchHistory: false, keepActivityHistory: true, syncActivityHistory: false },
        Collection: { healthy: true, items: () => [{ id: 'private-media', title: 'private-title' }] },
        ProfileHistory: { records: () => [{ id: 'private-history', completedAt: 100 }, { completedAt: 0 }] },
        NamedCollections: { healthy: true, collections: () => [{ id: 'private-list', name: 'private-name', count: 3 }] },
        collectionsPanel, historyStatsLayer,
        worldRepeater: { get count() { return loaders.length }, itemAt: i => loaders[i] },
        worldStack: { visible: true }, Loader: { Ready: 1, Error: 3 }
    }
    runInNewContext(source, context)
    return {
        collectionsPanel, historyStatsLayer, loaders, shell,
        run: (command, args) => JSON.parse(JSON.stringify(context.run(win, command, args)))
    }
}

test('personal reads return counts and status without projecting private fields', () => {
    const { run, collectionsPanel } = fixture()
    collectionsPanel.showing = true
    collectionsPanel.collectionId = 'private-list'
    assert.deepEqual(run('account.status'), {
        mode: 'localOnly', busy: false, onboardingRequired: false, accountFeaturesAvailable: true,
        syncState: 'inactive', restoreStage: 'none',
        historySettings: { rememberSearchHistory: false, keepActivityHistory: true, syncActivityHistory: false }
    })
    assert.deepEqual(run('account.library', { world: 'theatre' }), {
        world: 'theatre', ready: false, open: false, entryCount: 1
    })
    assert.deepEqual(run('account.history'), { ready: false, open: false, recordCount: 2, completedCount: 1 })
    assert.deepEqual(run('account.collections'), {
        open: true, overview: false, collectionCount: 1, memberCount: 3,
        selectedMemberCount: 3, hasUnsavedChanges: false
    })
})

test('cold Library navigation waits for the world and selects the tab on retry', () => {
    const { run, loaders } = fixture()
    assert.equal(run('account.open-library', { world: 'file:///private' }).error, 'INVALID_ARGUMENT')
    assert.equal(loaders.length, 0)
    assert.deepEqual(run('account.open-library', { world: 'biblio' }), {
        accepted: true, world: 'biblio', ready: false, open: false
    })
    loaders[0].status = 1
    loaders[0].item = { activeTab: 'discover' }
    assert.equal(run('account.library', { world: 'biblio' }).open, false)
    assert.deepEqual(run('account.open-library', { world: 'biblio' }), {
        accepted: true, world: 'biblio', ready: true, open: true
    })
    assert.equal(loaders.length, 1)
})

test('navigation preserves drafts and waits for the History page to load', () => {
    const { run, collectionsPanel, historyStatsLayer, shell } = fixture()
    assert.deepEqual(run('account.open-collections'), { accepted: true, open: true, overview: true })
    collectionsPanel.pendingChanges = true
    assert.equal(run('account.open-history').error, 'WRONG_TARGET')
    assert.equal(collectionsPanel.showing, true)
    collectionsPanel.pendingChanges = false
    assert.deepEqual(run('account.open-history'), { accepted: true, ready: false, open: false })
    historyStatsLayer.status = 1
    historyStatsLayer.item = { activeSection: 'stats', selectSection(section) { this.activeSection = section } }
    assert.deepEqual(run('account.open-history'), { accepted: true, ready: true, open: true })
    shell.playerOpen = true
    assert.equal(run('account.open-collections').error, 'WRONG_TARGET')
})
