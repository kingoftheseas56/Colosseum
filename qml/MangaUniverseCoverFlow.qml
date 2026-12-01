import QtQuick

// Editorial consumer: no acquisition model or selection. Native Universe
// pages handle volumeRequested with the exact row supplied by their catalogue.
MangaCoverFlow {
    id: showcase
    volumeWheel: false
    forceGlassTable: true
    signal volumeRequested(var volume)
    onOpened: index => showcase.volumeRequested(showcase.volumes[index])
}
