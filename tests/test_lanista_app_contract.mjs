// Exercise the actual QML dispatcher and JS modules with synthetic service owners.
// The companion Developer Edition tests cover native persistence and Qt conversions.
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync, readdirSync } from 'node:fs'
import { runInNewContext } from 'node:vm'

const qml = new URL('../qml/', import.meta.url)
const read = path => readFileSync(new URL(path, qml), 'utf8')
const main = read('Main.qml')
const jobs = [
    {id: 'first', world: 'theatre', state: 'failed', canRetry: true},
    {id: 'second', world: 'tankoban', state: 'failed', canDismiss: true}
]
const calls = []
const owners = {
    Qt: {md5: text => createHash('md5').update(text).digest('hex')},
    LocalDownloads: {
        activeJobs: () => jobs,
        retry: (...args) => {
            calls.push(['retry', ...args])
            Object.assign(jobs[0], {state: 'queued', canRetry: false, canCancel: true})
        },
        cancel: () => true, // Simulate a backend refusing to drop the row during a location move.
        dismissFailure: (...args) => {
            calls.push(['dismiss', ...args])
            jobs.pop()
        }
    }
}
const context = {boot: {visible: false}, AccountController: {mode: 'localOnly'}, win: {}}
const modules = [...main.matchAll(/^import "lanista\/(\w+\.js)" as (\w+)/gm)]
assert.deepEqual(modules.map(m => m[1]).sort(), readdirSync(new URL('lanista/', qml)).filter(f => f.endsWith('.js')).sort())
const registered = []
for (const [, file, alias] of modules) {
    const api = runInNewContext(read('lanista/' + file) + '\n;({commands, run})', {...owners}, {filename: file})
    context[alias] = api
    for (const spec of api.commands()) {
        assert.ok(spec.name && spec.description && spec.returns && typeof spec.arguments === 'object', file)
        registered.push(spec.name)
    }
}
const body = main.slice(main.indexOf('function lanistaApp('), main.indexOf('function lanistaPlayback('))
const app = runInNewContext(body + '\nlanistaApp', context)
const discovered = app({command: 'app.commands'}).commands
assert.equal(new Set(registered).size, registered.length)
assert.deepEqual(Array.from(discovered, entry => entry.name).sort(), registered.sort())
const call = (action, args) => app({command: 'app.call', action, args})
const strict = discovered.filter(entry => entry.strict)
const evidence = ['personal', 'registry'].map(name =>
    readFileSync(new URL('./lanista_positive_' + name + '.py', import.meta.url), 'utf8')).join('\n')
assert.ok(strict.length > 0)
for (const entry of strict) {
    assert.equal(call(entry.name, {unknownField: 1}).error, 'INVALID_ARGUMENT', entry.name)
    assert.ok(evidence.includes('"' + entry.name + '"'), 'Missing live scenario for ' + entry.name)
}
context.AccountController.mode = 'account'
assert.equal(call('personal.collections', {}).error, 'PROFILE_REQUIRED')
context.AccountController.mode = 'localOnly'
const listed = call('downloads.list', {}).result.jobs
const video = listed.find(job => job.world === 'theatre')
const manga = listed.find(job => job.world === 'tankoban')
assert.equal(call('downloads.retry', {id: manga.id}).error, 'WRONG_STATE')
assert.equal(call('downloads.dismiss-failure', {id: manga.id}).error, 'INVALID_ARGUMENT')
assert.deepEqual(calls, [])
assert.ok(call('downloads.retry', {id: video.id}).result.accepted)
assert.equal(call('downloads.cancel', {id: video.id, confirm: true}).error, 'WRONG_STATE')
assert.ok(call('downloads.dismiss-failure', {id: manga.id, confirm: true}).result.accepted)
assert.deepEqual(calls, [['retry', 'theatre', 'first'], ['dismiss', 'tankoban', 'second']])
console.log('PASS', registered.length, 'registered commands,', strict.length, 'strict contracts, profile guard and exact failure routing')
