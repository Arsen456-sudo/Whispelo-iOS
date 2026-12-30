# Whisp v1 in Whispelo for iOS

## Local scope

Open a conversation profile, choose Whisp, enable the feature and separately choose to create a local companion. Skipping the introduction records only the dismissal. Creation never sends a message or an invitation. An admin can create a local group companion. The device that created a companion owns its name and style. Other participants and linked devices cannot see it.

The client protocol in SignalServiceKit/Protos/Specifications/SignalService.proto has no Whisp capability, invitation, shared state or sync record. There is no compatible service implementation in this checkout. Server support has not been verified outside this repository. No network adapter is installed. No existing Signal field is overloaded.

## Local data and scoring

The existing database holds three versioned KeyValueStore collections. Whisp.introduction.v1 stores consent and the last introduction page. Whisp.local.v1 stores one record per thread. Whisp.badge.v1 is a small projection for list layout. Deleting a conversation removes these records. Hiding it only disables display. An app deletion or database reset can remove local data.

Only inserted incoming messages and sent outgoing messages enter the tracker. An outgoing receipt update does not constitute a new send. At transaction finalization the tracker rechecks the stored message, author, membership and attachment metadata. Local call termination requires an established individual call or an observed remote participant during a joined group call. Calls on other devices do not count here.

The reducer receives an event ID, a participant ID, membership, a timestamp and media/call flags. It never receives message bodies, media bytes or audio. It stores the first qualifying event ID per sender and sets of contributors in the current scoring bucket. The following active UTC day replaces these sets. A dormant conversation retains its last bucket until replaced or deleted. History stores milestone type, date and numeric value. Disappearing messages may leave activity metadata. No new analytics, push notifications or external storage are used.

A UTC day can award 20 points for the threshold of distinct senders, 5 for media, 5 for a second exchange and 10 for a completed call. Group thresholds are 2 through three members, 3 through five, 4 through ten, then 5 plus one per additional twelve members up to 10. Current members are intersected with contributors before applying a threshold. Previously granted points are retained. There is no reliable general bot marker for ordinary Signal accounts. Known nonconversation threads and service interactions are excluded.

The local tracker uses incoming server timestamps, outgoing send timestamps and the local call end time. It rejects future dates, earlier buckets and stale deliveries from previous days. Old offline messages are not backfilled. It cannot establish a trusted global clock, prevent every local clock manipulation or guarantee agreement across devices.

## Requirements before shared mode can ship

1. Negotiate an explicit versioned capability for all receiving clients and linked devices. Keep unsupported threads local. Do not export local records or auto-convert existing companions.
2. Define encrypted invitation, acceptance, decline and revoke events with conversation binding and unique request IDs. Both peers must accept the same invitation before birth. For groups require the current authenticated administrator and bind events to the group membership revision. Recheck authorization after a membership or role change. Exclude former members from subsequent delivery.
3. Add a versioned encrypted event envelope to the supported messaging and linked-device protocols. Use existing authenticated Signal delivery and device fan-out. Never send raw participant lists, message texts, attachments or a plaintext activity feed to a service. Obtain privacy review before sending even aggregated activity.
4. Agree on UTC epoch, trusted delivery timestamps, eligibility rules, bot capabilities and a versioned score table. Reconcile per-day contributions by set union of authorized unique events, then recompute the capped awards. Never sum two independent XP snapshots. Shared name and appearance changes require an accepted peer or a current group admin and a matching base revision.
5. Provide an authenticated ordered revision stream or an equivalent conflict protocol backed by encrypted snapshots. Persist an idempotent outbox, retry on reconnect and fetch missing revisions before applying newer ones. Reject cross-thread updates, unsupported versions and stale permissions. Commit a cursor with the validated state in a single database transaction. The current WhispSyncCursor only checks version, Whisp ID, order and recent replay IDs. The transport must authenticate the sender, guarantee stable event IDs and validate the payload. The cursor is not a network service.
6. Keep visibility, haptics, intensity and notification preferences local. Decide how deletion, transfer and device removal affect retained metadata before adding any backup format.

## Verification

The platform-independent model and state machine are tested in SignalServiceKitTests/WhispTests.swift. Eight XCTest cases passed with Swift 6.2 on Windows using the original core sources and a temporary XCTest entry point. The iOS target, database hooks and the following device checks still require Xcode.

- Fresh update, interruption, resume, skip, relaunch, explicit opt-in, replay, no automatic creation.
- Direct and group creation, role changes, message requests, blocked peers, old clients, deleted threads and hidden companions.
- Sent, failed, retried, edited and deleted messages, media, read receipts, notification extension writes, concurrent activity, disconnected calls and calls with no remote participant.
- Fast tabs and back gestures, list reuse, long names, badges, midnight UTC, timezone changes, offline resume and app backgrounding.
- Every preview with progress unchanged, rapid taps, interruption during birth, level rewards, locked colors, sleep, wake, anniversary.
- Small and large phones, landscape, light and dark themes, large accessibility sizes, VoiceOver, Reduce Motion and Low Power Mode. Profile scrolling, typing and power with Instruments. The renderer targets 60 FPS full, 30 compact during reactions and 24 in reduced modes. List icons do not run display links.
