# Whispelo service and privacy information

Whispelo is an independent experimental client. Its maintainer does not operate the Signal service. The public repository provides code and no guarantee of access to a third-party network.

A build configured with the default production endpoints can communicate with Signal services during registration, messaging, calls, media transfer, account management and backups. See [endpoint configuration](SignalServiceKit/Environment/TSConstants.swift) and [Signal service terms and privacy information](https://signal.org/legal/). Registration may use a phone number and verification codes. Contact discovery, camera, microphone, photo library and location features depend on permissions and features you choose. Account data, messages, profile images and settings can be stored locally. The experimental profile design may retain the local cover and background separately from the shared avatar.

The fork disables the fundraising and contact-support screens. Other upstream features may open third-party websites, services or diagnostic flows. Review prompts before sharing information. GitHub hosts this source and processes requests under its own policies. Never post private conversations, credentials, recovery keys, phone numbers or diagnostic archives in issues.

This document describes the source snapshot. Review service authorization, applicable privacy obligations, third-party agreements and signing capabilities separately before deploying or distributing a client.
