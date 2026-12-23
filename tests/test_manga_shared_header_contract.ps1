$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$reading = Get-Content (Join-Path $root 'qml\MangaReadingRoom.qml') -Raw
$chapter = Get-Content (Join-Path $root 'qml\MangaChapterSeriesView.qml') -Raw
$sharedPath = Join-Path $root 'qml\MangaSeriesSharedHeader.qml'

function Require([bool]$ok, [string]$message) {
    if (-not $ok) { throw "FAIL: $message" }
}

Require (Test-Path $sharedPath) 'shared manga series header component is missing'
$shared = Get-Content $sharedPath -Raw
Require ($reading -match 'MangaSeriesSharedHeader\s*\{') 'Tankoban mode does not use shared header'
Require ($chapter -match 'MangaSeriesSharedHeader\s*\{') 'Chapter mode does not use shared header'
Require ($shared -match 'qsTr\("Volumes"\)') 'shared header is missing Volumes'
Require ($shared -match 'qsTr\("Chapters"\)') 'shared header is missing Chapters'
Require ($shared.IndexOf('qsTr("Volumes")') -lt $shared.IndexOf('qsTr("Chapters")')) 'mode order must be Volumes then Chapters'
Require ($shared -match 'objectName:\s*"mangaSeriesModeSwitch"') 'shared mode switch lacks stable objectName'
Require ($shared -match 'objectName:\s*"mangaSeriesLibraryButton"') 'Library lacks stable shared-header objectName'
Require ($shared -match 'root\.librarySaved \? qsTr\("In Library"\) : qsTr\("\+ Library"\)') 'Library action must name both saved states'
Require ($reading -notmatch '(?<!Vault)LibraryButton\s*\{') 'Tankoban mode still owns a separate LibraryButton'
Require ($chapter -notmatch '(?<!Vault)LibraryButton\s*\{') 'Chapter mode still owns a separate LibraryButton'
Write-Output 'MANGA_SHARED_HEADER_CONTRACT_OK'
