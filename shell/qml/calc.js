.pragma library
// + - x / % and brackets, worked out by hand so nothing typed is ever run as code.
const signs = "+−×÷";
function add(line, k) {
    const last = line.slice(-1);
    if (signs.includes(k) && signs.includes(last) && last) return k === "−" && "×÷".includes(last) ? line + k : line.slice(0, -1) + k;
    if (k === "." && /\d*\.\d*$/.test(line)) return line;
    if (signs.includes(k) && k !== "−" && (!last || last === "(")) return line;
    return line + k;
}
function solve(line) {
    let i = 0;
    const s = line.replace(/\s/g, "");
    if (!s || !/[0-9]/.test(s)) return null;
    function atom() {
        if (s[i] === "−") { i++; return -atom(); }
        let v;
        if (s[i] === "(") {
            i++; v = sum();
            if (i < s.length) { if (s[i] !== ")") throw 0; i++; }
        } else {
            const m = /^(\d+\.?\d*|\.\d+)(e[+-]?\d+)?/.exec(s.slice(i));
            if (!m) throw 0;
            i += m[0].length; v = parseFloat(m[0]);
        }
        while (s[i] === "%") { v /= 100; i++; }
        return v;
    }
    function product() {
        let v = atom();
        while (i < s.length && ("×÷(".includes(s[i]))) {
            const o = s[i] === "(" ? "×" : s[i++], r = atom();
            v = o === "×" ? v * r : v / r;
        }
        return v;
    }
    function sum() {
        let v = product();
        while (s[i] === "+" || s[i] === "−") { const o = s[i++], r = product(); v = o === "+" ? v + r : v - r; }
        return v;
    }
    try {
        const v = sum();
        if (i !== s.length || !isFinite(v)) return null;
        return ("" + parseFloat(v.toPrecision(14))).replace("-", "−").replace("e−", "e-");
    } catch (e) { return null; }
}
