// 块级 Markdown 渲染（web/lib/md.js）的测试：node --test test/*.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { md, mdBlock } from "../web/lib/md.js";

test("mdBlock: headings are one level deeper so they do not fight the page title", () => {
  assert.equal(mdBlock("# 标题"), "<h2>标题</h2>");
  assert.equal(mdBlock("### 小节"), "<h4>小节</h4>");
  assert.equal(mdBlock("###### 最深层"), "<h6>最深层</h6>", "h7 does not exist: the level stops at h6");
});

test("mdBlock: unordered and ordered lists", () => {
  assert.equal(mdBlock("- 第一项\n- 第二项"), "<ul><li>第一项</li><li>第二项</li></ul>");
  assert.equal(mdBlock("* 星号\n+ 加号"), "<ul><li>星号</li><li>加号</li></ul>");
  assert.equal(mdBlock("1. 一\n2. 二"), "<ol><li>一</li><li>二</li></ol>");
});

test("mdBlock: a table with a header, a separator row and body rows", () => {
  const out = mdBlock("| 名称 | 数量 |\n| --- | --- |\n| 苹果 | 3 |\n| 梨 | 5 |");
  assert.equal(out, "<table><thead><tr><th>名称</th><th>数量</th></tr></thead><tbody>"
    + "<tr><td>苹果</td><td>3</td></tr><tr><td>梨</td><td>5</td></tr></tbody></table>");
});

test("mdBlock: fenced code is escaped, no inline Markdown inside", () => {
  assert.equal(mdBlock("```js\nconst a = 1 < 2 && \"x\";\n`**b**`\n```"),
    "<pre><code>const a = 1 &lt; 2 &amp;&amp; &quot;x&quot;;\n`**b**`</code></pre>");
});

test("mdBlock: quotes, rules and paragraphs", () => {
  assert.equal(mdBlock("> 引用\n> 第二行"), "<blockquote>引用\n第二行</blockquote>");
  assert.equal(mdBlock("---"), "<hr>");
  assert.equal(mdBlock("第一行\n第二行\n\n第二段"), "<p>第一行\n第二行</p>\n<p>第二段</p>");
});

test("mdBlock: inline Markdown still applies inside blocks", () => {
  assert.equal(mdBlock("**粗** 和 [链接](https://example.com)"), "<p><strong>粗</strong> 和 "
    + "<a href=\"https://example.com\" target=\"_blank\" rel=\"noopener noreferrer\">链接</a></p>");
});

test("mdBlock: empty input and blank lines", () => {
  assert.equal(mdBlock(""), "");
  assert.equal(mdBlock("  \n\n \n"), "");
  assert.equal(mdBlock("\n\n# 标题\n\n"), "<h2>标题</h2>");
});

test("mdBlock: user input is escaped, never inserted as HTML", () => {
  assert.equal(mdBlock("<img src=x onerror=alert(1)>"), "<p>&lt;img src=x onerror=alert(1)&gt;</p>");
});

test("md: the original inline behavior is unchanged", () => {
  assert.equal(md(""), "");
  assert.equal(md("**粗体**"), "<strong>粗体</strong>");
  assert.equal(md("`代码`"), "<code>代码</code>");
  assert.equal(md("[文档](https://example.com)"), "<a href=\"https://example.com\" target=\"_blank\" rel=\"noopener noreferrer\">文档</a>");
  assert.equal(md("见 https://example.com/a"), "见 <a href=\"https://example.com/a\" target=\"_blank\" rel=\"noopener noreferrer\">example.com/a</a>");
  assert.equal(md("<i>x</i>"), "&lt;i&gt;x&lt;/i&gt;");
  assert.equal(md("[不安全的链接](javascript:alert(1))"), "[不安全的链接](javascript:alert(1))", "only http(s) and mailto links go through");
});
