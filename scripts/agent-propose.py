#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
#
# agent-propose.py -- phase 8.5: the world-agent opens fix PROPOSALS
# from /db incidents.  A proposal is never merged automatically: it is
# recorded in fix_proposals with status 'proposed' and a human must
# approve it (review-proposal.sh) before merge-proposal.sh can apply
# it -- and even then only with green tests.
#
# Usage:
#   python3 scripts/agent-propose.py --db gnuai --repo neuron-translator \
#       --min-incidents 2 --proposals-dir /srv/proposals
#
# For each incident kind with >= --min-incidents occurrences since
# --since (default: all), a proposal row + a patch stub are created.
# Existing open proposals for the same kind are not duplicated.

import argparse
import os
import subprocess
import sys
import tempfile


def q(s):
    """SQL-quote a string literal."""
    return str(s).replace("'", "''")

TEMPLATES = {
    'crash': 'Fix crash reported by {n} incident(s): add a regression test '
             'reproducing the crash and guard the faulting path.',
    'timeout': 'Fix timeout reported by {n} incident(s): bound the operation '
               'and add a watchdog/retry path.',
    'restart': 'Fix unexpected restarts ({n} incidents): persist state before '
               'restart and recover on boot.',
    'regression': 'Fix regression ({n} incidents): restore the previous '
                  'behaviour behind a flag and add a bench assertion.',
    'canary-rollback': 'Fix canary rollback cause ({n} incidents): analyse '
                       'the canary probe diff and patch the candidate.',
}


def psql(db, sql):
    return subprocess.run(['psql', '-d', db, '-tA', '-c', sql],
                          capture_output=True, text=True, timeout=60)


def main():
    ap = argparse.ArgumentParser(description='phase 8.5: open fix proposals from incidents')
    ap.add_argument('--db', default='gnuai')
    ap.add_argument('--repo', required=True, help='target repository')
    ap.add_argument('--min-incidents', type=int, default=2)
    ap.add_argument('--since', type=int, default=0, help='epoch; 0 = all incidents')
    ap.add_argument('--proposals-dir', default=None,
                    help='default: a fresh mktemp dir (0700) under $HOME')
    args = ap.parse_args()
    if args.proposals_dir is None:
        # never a fixed world-readable /tmp path: a private mktemp dir
        # (mode 0700) under the user's HOME
        args.proposals_dir = tempfile.mkdtemp(
            prefix='.gnuai-proposals-', dir=os.path.expanduser('~'))
        print('# proposals dir: %s' % args.proposals_dir, file=sys.stderr)

    where = 'detected_at > to_timestamp(%d)' % args.since if args.since else 'true'
    # group by incident FAMILY (kind before ':') so 'crash:a', 'crash:b'
    # count together as 'crash'
    r = psql(args.db, "select split_part(kind, ':', 1), count(*)"
                      " from incidents where %s"
                      " group by 1 order by count(*) desc" % where)
    if r.returncode != 0:
        sys.exit('agent-propose: psql failed: %s' % r.stderr.strip())
    os.makedirs(args.proposals_dir, exist_ok=True)
    opened = 0
    for line in r.stdout.splitlines():
        if not line.strip():
            continue
        kind, cnt = line.split('|')[0], int(line.split('|')[1])
        if cnt < args.min_incidents:
            continue
        # no duplicate open proposal for the same kind+repo
        dup = psql(args.db, "select count(*) from fix_proposals where"
                            " incident_kind = '%s' and repo = '%s'"
                            " and status in ('proposed','approved')"
                    % (q(kind), q(args.repo)))
        if dup.returncode == 0 and dup.stdout.strip() not in ('', '0'):
            print('# skip %s: proposal already open' % kind, file=sys.stderr)
            continue
        desc = TEMPLATES.get(kind, 'Investigate %s incidents' % kind).format(n=cnt)
        r = psql(args.db, "insert into fix_proposals (incident_kind,"
                          " incident_count, repo, description, patch_path)"
                          " values ('%s', %d, '%s', '%s', '') returning id"
                 % (q(kind), cnt, q(args.repo), q(desc)))
        if r.returncode != 0:
            print('# insert failed for %s: %s' % (kind, r.stderr.strip()),
                  file=sys.stderr)
            continue
        # psql also prints the "INSERT 0 1" command tag: keep the numeric id
        pid = [l.strip() for l in r.stdout.splitlines()
               if l.strip().isdigit()][-1]
        patch = os.path.join(args.proposals_dir, '%s.patch' % pid)
        with open(patch, 'w') as f:
            f.write('# proposal %s: %s\n# TODO(world-agent): real patch here\n'
                    % (pid, desc))
        psql(args.db, "update fix_proposals set patch_path = '%s' where id = %s"
             % (q(patch), pid))
        opened += 1
        print('# proposal %s opened: %s (%d incidents) -> %s'
              % (pid, kind, cnt, patch), file=sys.stderr)
    print('{"opened": %d}' % opened)
    sys.exit(0)


if __name__ == '__main__':
    main()
