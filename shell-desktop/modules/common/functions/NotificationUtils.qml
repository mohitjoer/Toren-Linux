pragma Singleton
import Quickshell

Singleton {
    id: root
    /**
     * @param { string } summary 
     * @returns { string }
     */
    function findSuitableMaterialSymbol(summary = "") {
        const defaultType = 'chat';
        if (summary.length === 0) return defaultType;

        const keywordsToTypes = {
            'reboot': 'restart_alt',
            'record': 'screen_record',
            'battery': 'power',
            'power': 'power',
            'screenshot': 'screenshot_monitor',
            'welcome': 'waving_hand',
            'time': 'scheduleb',
            'installed': 'download',
            'configuration reloaded': 'reset_wrench',
            'unable': 'question_mark',
            "couldn't": 'question_mark',
            'config': 'reset_wrench',
            'update': 'update',
            'ai response': 'neurology',
            'control': 'settings',
            'upsca': 'compare',
            'music': 'queue_music',
            'install': 'deployed_code_update',
            'input': 'keyboard_alt',
            'preedit': 'keyboard_alt',
            'startswith:file': 'folder_copy', // Declarative startsWith check
        };

        const lowerSummary = summary.toLowerCase();

        for (const [keyword, type] of Object.entries(keywordsToTypes)) {
            if (keyword.startsWith('startswith:')) {
                const startsWithKeyword = keyword.replace('startswith:', '');
                if (lowerSummary.startsWith(startsWithKeyword)) {
                    return type;
                }
            } else if (lowerSummary.includes(keyword)) {
                return type;
            }
        }

        return defaultType;
    }

    /**
     * @param { number | string | Date } timestamp 
     * @returns { string }
     */
    function getFriendlyNotifTimeString(timestamp) {
        if (!timestamp) return '';
        const messageTime = new Date(timestamp);
        const now = new Date();
        const diffMs = now.getTime() - messageTime.getTime();

        // Less than 1 minute
        if (diffMs < 60000)
            return 'Now';

        // Same day - show relative time
        if (messageTime.toDateString() === now.toDateString()) {
            const diffMinutes = Math.floor(diffMs / 60000);
            const diffHours = Math.floor(diffMs / 3600000);

            if (diffHours > 0) {
                return `${diffHours}h`;
            } else {
                return `${diffMinutes}m`;
            }
        }

        // Yesterday
        if (messageTime.toDateString() === new Date(now.getTime() - 86400000).toDateString())
            return 'Yesterday';

        // Older dates
        return Qt.formatDateTime(messageTime, "MMMM dd");
    }

    function processNotificationBody(body, appName) {
        let processedBody = body
        
        // Clean Chromium-based browsers notifications - remove first line
        if (appName) {
            const lowerApp = appName.toLowerCase()
            const chromiumBrowsers = [
                "brave", "chrome", "chromium", "vivaldi", "opera", "microsoft edge"
            ]

            if (chromiumBrowsers.some(name => lowerApp.includes(name))) {
                const lines = body.split('\n\n')

                if (lines.length > 1 && lines[0].startsWith('<a')) {
                    processedBody = lines.slice(1).join('\n\n')
                }
            }
        }

        return safeMarkup(processedBody).replace(/<img/gi, '\n\n<img')
    }

    /**
     * Keeps the few tags a notification may use (b, i, u, br, a, img) and drops
     * every other one, with all attributes but a web link's address and the path
     * of a picture on this computer. The text parts load whatever a tag names,
     * so a picture from the web would tell its sender when and where from the
     * message was read.
     * @param { string } body
     * @returns { string }
     */
    function safeMarkup(body) {
        return String(body ?? "").replace(/<[\/!?a-z][^<>]*>|[<>]/gi, tag => {
            const m = tag.match(/^<(\/?)\s*([a-z]+)(?=[\s\/>])([^]*)>$/i)
            if (!m)
                return tag === "<" ? "&lt;" : tag === ">" ? "&gt;" : ""
            const name = m[2].toLowerCase()
            if (["b", "i", "u"].includes(name))
                return `<${m[1]}${name}>`
            if (name === "br")
                return "<br>"
            const value = attr => {
                // exec, as Qt's JavaScript has no matchAll
                const each = /([^\s=\/"']+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"']+)))?/g
                for (let a = each.exec(m[3]); a; a = each.exec(m[3]))
                    if (a[1].toLowerCase() === attr)
                        return (a[2] ?? a[3] ?? a[4] ?? "").replace(/[\x00-\x1f]/g, "").trim().replace(/"/g, "&quot;")
                return ""
            }
            if (name === "a") {
                if (m[1])
                    return "</a>"
                const href = value("href")
                return /^(https?:\/\/|mailto:)/i.test(href) ? `<a href="${href}">` : "<a>"
            }
            if (name === "img" && !m[1]) {
                const src = value("src")
                return /^(file:\/\/)?\/(?![\/\\])/i.test(src) && !src.includes("&#") ? `<img src="${src}">` : ""
            }
            return ""
        })
    }
}
