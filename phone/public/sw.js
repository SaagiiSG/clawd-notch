// Shows the Mac's pings as this Home Screen app's own notifications; a tap opens the app on that session.
self.addEventListener("push", (event) => {
  const { title, body, url } = event.data.json()
  event.waitUntil(self.registration.showNotification(title, { body, icon: "/apple-touch-icon.png", data: { url } }))
})

self.addEventListener("notificationclick", (event) => {
  event.notification.close()
  const url = new URL(event.notification.data.url, self.location.origin).href
  event.waitUntil(
    (async () => {
      const [open] = await self.clients.matchAll({ type: "window" })
      if (!open) return self.clients.openWindow(url)
      await open.focus()
      return open.navigate(url)
    })()
  )
})
