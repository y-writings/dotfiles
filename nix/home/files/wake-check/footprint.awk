# Assign each PID once to its closest named ancestor, including itself.
BEGIN {
    n = split(roots, names, ",")
    for (i = 1; i <= n; i++) selected[names[i]] = 1
}

/^[0-9][0-9][0-9][0-9]-/ {
    report()
    stamp = $0
    count = 0
    delete parent
    delete label
    delete footprint
}

/^origin / {
    for (i = 2; i <= NF; i++) {
        split($i, fields, /[=\/]/)
        count++
        parent[fields[1]] = fields[2]
        label[fields[1]] = fields[3]
    }
}

/^app=/ {
    for (i = 3; i <= NF; i++) {
        split($i, fields, /[=\/]/)
        footprint[fields[1]] = fields[2]
    }
}

function report(    pid, root, depth, total, missing, known) {
    for (pid in footprint) {
        root = pid
        depth = 0
        while (root in parent && !(label[root] in selected) && ++depth <= count)
            root = parent[root]
        if (!(root in label) || !(label[root] in selected)) continue
        if (footprint[pid] == "?") missing[root]++
        else {
            known[root]++
            total[root] += footprint[pid]
        }
    }
    for (root in known)
        printf "%s %s[%s] %.0f%s B\n", stamp, label[root], root, total[root], missing[root] ? "+" : ""
    for (root in missing)
        if (!known[root]) printf "%s %s[%s] ? B\n", stamp, label[root], root
}

END { report() }
