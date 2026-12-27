// node --test shell-desktop/modules/common/functions/NotificationUtils.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const qml = readFileSync(new URL("./NotificationUtils.qml", import.meta.url), "utf8");
const from = qml.indexOf("function safeMarkup(");
const safeMarkup = new Function(`return ${qml.slice(from, qml.indexOf("\n    }", from) + 6)}`)();

test("keeps what a notification may use", () => {
    assert.equal(safeMarkup("<b>Hi</b> <I>there</I><br/>a &lt; b"), "<b>Hi</b> <i>there</i><br>a &lt; b");
    assert.equal(safeMarkup('<a class="x" href="https://example.org/?a=1&amp;b=2">go</a>'), '<a href="https://example.org/?a=1&amp;b=2">go</a>');
    assert.equal(safeMarkup('<img src="/tmp/a b.png" alt="x"/>'), '<img src="/tmp/a b.png">');
    assert.equal(safeMarkup("<img src='file:///tmp/a.png'>"), '<img src="file:///tmp/a.png">');
    assert.equal(safeMarkup("<a href=https://example.org/a?b=c>go</a>"), '<a href="https://example.org/a?b=c">go</a>');
    assert.equal(safeMarkup(`<a title="href='https://other.example'" href="https://example.org/a\nb">go</a>`), '<a href="https://example.org/ab">go</a>');
    assert.equal(safeMarkup("1 < 2 and 3 > 2"), "1 &lt; 2 and 3 &gt; 2");
    assert.equal(safeMarkup(undefined), "");
});

test("loads nothing from the web and opens only web links", () => {
    for (const bad of [
        '<img src="http://x/a.png">', "<IMG SRC='https://x/a.png'>", "<img src=http://x/a.png>", '<img\nsrc="//x/a.png">',
        '<img src="file:////x/a.png">', '<img src="&#104;ttp://x/a.png">', '<img src="/&#47;x/a.png">', '<img src="/\\x/a.png">',
        `<img alt="src='/tmp/a.png'" src="http://x/a.png">`, '<img alt="/a" data-src="/a" src="http://x">',
        '<body background="http://x/a.png">', '<table background="http://x/a.png"><tr><td>', '<link rel="stylesheet" href="http://x/a.css">',
        "<style>b{background-image:url(http://x/a.png)}</style>", '<b style="background-image:url(http://x/a.png)">',
        '<<img src="http://x/a.png">', '<img src="http://x/a.png"', '<b/><img/src="http://x/a.png">',
    ]) {
        const got = safeMarkup(bad);
        assert.doesNotMatch(got, /<(?!\/?[biu]>|br>|a>|\/a>)/, `${bad} -> ${got}`);
    }
    for (const href of ["file:///etc/passwd", "javascript:x", "smb://x/y", "/bin/sh"])
        assert.equal(safeMarkup(`<a href="${href}">x</a>`), "<a>x</a>");
});
