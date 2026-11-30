import SpriteKit

// Heroes, bugs, weapons, and effects of the Night Shift scene.
extension NightShiftScene {
    // MARK: Heroes

    func update(_ hero: Hero, _ dt: TimeInterval) {
        let step = CGFloat(dt)
        let awake = isAwake(hero)
        hero.cooldown -= dt
        hero.special -= dt
        hero.burstIn -= dt
        hero.dash -= dt
        hero.flash -= dt

        if hero.dropIn > 0 {
            hero.dropIn -= dt
        } else if hero.height > 0 || hero.lift > 0 {
            hero.lift -= px * 700 * gravityScale * step
            hero.height += hero.lift * step
            if hero.height <= 0 {
                hero.height = 0
                hero.lift = 0
                hero.stretch = -0.3
                dust(at: hero.node.position)
                // The name tag shows once the hero stands on the floor.
                if hero.tag.alpha == 0 { hero.tag.run(.fadeAlpha(to: 0.35, duration: 0.2)) }
            }
        }

        var desired = CGVector.zero
        if hero.dropIn > 0 || hero.height > px * 20 {
            // Still in the air.
        } else if hero.stun > 0 {
            hero.stun -= dt
            hero.body.zRotation += 16 * step * hero.spin
            if hero.stun <= 0 { hero.body.zRotation = 0 }
        } else if !awake {
            let toHome = hero.home - hero.node.position
            if toHome.length > px * 5 {
                desired = toHome.unit * (hero.art.speed * px * speedScale * 0.8)
                hero.facing = toHome.dx < 0 ? -1 : 1
            } else {
                hero.snoreIn -= dt
                if hero.snoreIn <= 0 {
                    hero.snoreIn = 1.3
                    floatText("z", at: hero.node.position + CGVector(dx: px * 6, dy: px * 12), color: 0xBFD0FF)
                }
            }
            hero.mode = .patrol
            hero.target = nil
        } else {
            switch hero.mode {
            case .busy(let until):
                if time >= until { hero.mode = .patrol }
            case .rally(let point, let until):
                desired = rally(hero, around: point)
                if time >= until { hero.mode = .patrol }
            case .patrol:
                desired = patrol(hero, dt)
            }
        }

        // Everybody runs from the spot where a meteor will land.
        if awake, hero.stun <= 0, let hazard = hazards.first(where: { $0.center.distance(to: hero.node.position) < $0.radius + px * 8 }) {
            desired = (hero.node.position - hazard.center).unit * (hero.art.speed * px * speedScale * 1.8)
        }

        let responsiveness: CGFloat = hero.stun > 0 ? 2.5 : 9
        hero.velocity = hero.velocity + (desired - hero.velocity) * min(1, responsiveness * step)
        var position = clamped(hero.node.position + hero.velocity * step)
        for other in heroes where other !== hero {
            let offset = position - other.node.position
            if offset.length < px * 16, offset.length > 0.01 {
                position = position + offset.unit * ((px * 16 - offset.length) * 0.6)
            }
        }
        position = clamped(avoidingObstacles(position, radius: px * 5))
        hero.node.position = position
        hero.node.zPosition = 10 + (1 - position.y / size.height)

        // Squash on a stop, stretch on a start, and a spring that settles both.
        let isMoving = hero.velocity.length > px * 7
        if isMoving != hero.wasMoving {
            hero.wasMoving = isMoving
            hero.stretchSpeed += isMoving ? 2.5 : -2.5
            if isMoving, hero.height == 0 { dust(at: position) }
        }
        hero.walked += hero.velocity.length * step
        hero.stretchSpeed += (-260 * hero.stretch - 18 * hero.stretchSpeed) * step
        hero.stretch = min(max(hero.stretch + hero.stretchSpeed * step, -0.45), 0.45)
        let isSleeping = !awake && !isMoving
        let breath = isMoving ? 0 : 0.035 * sin(CGFloat(time) * (isSleeping ? 1.6 : 3) + hero.phase)
        hero.body.texture = hero.flash > 0 ? hero.whiteFrame
            : isSleeping ? hero.sleepFrame
            : hero.frames[isMoving ? Int(hero.walked / (px * 3)) % 2 : 0]
        hero.body.xScale = hero.facing * (1 - hero.stretch) * heroScale
        hero.body.yScale = (1 + hero.stretch + breath) * heroScale
        hero.body.position.y = hero.height
        hero.shadow.setScale(max(0.4, 1 - hero.height / (px * 60)))

        for (index, digit) in hero.halo.enumerated() {
            let angle = CGFloat(time) * 2.4 + CGFloat(index) / CGFloat(hero.halo.count) * 2 * .pi
            digit.position = CGPoint(x: cos(angle) * px * 10, y: px * 6 + sin(angle) * px * 4 + hero.height)
            digit.zPosition = sin(angle) > 0 ? -0.5 : 0.5
            digit.alpha = !isSleeping && time >= hero.haloReady[index] ? 1 : 0
        }
    }

    /// During an alarm the heroes ring the point. Otherwise the hero goes to it.
    private func rally(_ hero: Hero, around point: CGPoint) -> CGVector {
        let isAlarm = time < alarmUntil
        let index = CGFloat(heroes.firstIndex { $0 === hero } ?? 0)
        var spot = point
        if isAlarm {
            // An arc above the password field.
            let angle = .pi * (index + 0.5) / CGFloat(heroes.count)
            spot = point + CGVector(dx: cos(angle) * px * 46, dy: px * 14 + sin(angle) * px * 22)
        } else if time < breakUntil {
            // A circle around the coffee machine.
            let angle = 2 * .pi * index / CGFloat(heroes.count)
            spot = point + CGVector(dx: cos(angle) * px * 26, dy: sin(angle) * px * 16)
        }
        let offset = spot - hero.node.position
        if offset.length > px * 5 {
            hero.facing = offset.dx < 0 ? -1 : 1
            return offset.unit * (hero.art.speed * px * speedScale * 1.8)
        }
        hero.facing = point.x < hero.node.position.x ? -1 : 1
        if isAlarm, hero.cooldown <= 0 {
            hero.cooldown = .random(in: 0.5...1.1)
            attack(hero, toward: point, target: nil, duelist: nil, isMock: true)
        }
        return .zero
    }

    private func patrol(_ hero: Hero, _ dt: TimeInterval) -> CGVector {
        let position = hero.node.position
        let speed = hero.art.speed * px * speedScale

        var aimPoint: CGPoint?
        var isDuel = false
        if let foe = hero.foe, time < hero.foeUntil {
            aimPoint = foe.node.position
            isDuel = true
        } else {
            if hero.foe != nil {
                hero.foe = nil
                if level.situation != .civilWar { say(hero, ["truce", "LGTM", "fine."].randomElement()!) }
            }
            if hero.target == nil || hero.target!.isDead {
                // At most two heroes hunt one bug. The rest patrol, so the squad spreads out.
                func hunters(_ bug: Bug) -> Int {
                    heroes.filter { $0 !== hero && $0.target === bug }.count
                }
                func cost(_ bug: Bug) -> CGFloat {
                    bug.node.position.distance(to: position) + CGFloat(hunters(bug)) * px * 45
                }
                hero.target = bugs
                    .filter { !$0.isDead && ($0.kind == .boss || hunters($0) < 2) }
                    .min { cost($0) < cost($1) }
            }
            aimPoint = hero.target?.node.position
        }

        guard let aimPoint else {
            if hero.pause > 0 {
                hero.pause -= dt
                return .zero
            }
            if position.distance(to: hero.goal) < px * 5 {
                hero.goal = randomPoint()
                hero.pause = .random(in: 0.3...1.8)
                return .zero
            }
            hero.facing = hero.goal.x < position.x ? -1 : 1
            return (hero.goal - position).unit * (speed * 0.6)
        }

        let offset = aimPoint - position
        let aim = offset.unit
        hero.facing = aim.dx < 0 ? -1 : 1
        let range = hero.art.range * px * hero.reach
        let hasCrowd = !isDuel && bugs.count >= 4

        if hero.id == .cursor {
            // Cursor dashes in and clicks.
            if offset.length < px * 7 {
                if hero.cooldown <= 0 {
                    hero.cooldown = 0.55
                    hero.dash = 0
                    hero.stretch = 0.25
                    ring(at: aimPoint, radius: px * 9, color: 0xFFFFFF)
                    floatText("click", at: aimPoint + CGVector(dx: 0, dy: px * 8), color: 0xFFFFFF)
                    if isDuel, let foe = hero.foe {
                        stun(foe, from: aim, line: Self.hurtLines.randomElement())
                    } else if let bug = hero.target {
                        damage(bug, 3, from: aim)
                    }
                    if hero.special <= 0, hasCrowd { selectAll(hero) }
                }
                return .zero
            }
            if offset.length < px * 40, hero.cooldown <= 0, hero.dash <= 0 {
                hero.dash = 0.35
                hero.stretch = 0.3
            }
            if hero.dash > 0 {
                afterimage(hero)
                return aim * (speed * 3.4)
            }
            return aim * speed
        }

        if offset.length < range * 1.4 {
            if hero.special <= 0, hasCrowd {
                switch hero.id {
                case .claude: ultrathink(hero, aim: aim)
                case .codex: patchBomb(hero, at: aimPoint)
                case .grok: rocketStrike(hero, at: aimPoint)
                default: fullCircle(hero)
                }
            } else if hero.id == .codex {
                // Codex fires bursts of six.
                if hero.burst > 0 {
                    if hero.burstIn <= 0 {
                        hero.burst -= 1
                        hero.burstIn = 0.085
                        if hero.burst == 0 { hero.cooldown = 0.8 }
                        attack(hero, toward: aimPoint, target: hero.target, duelist: isDuel ? hero : nil, isMock: false)
                    }
                } else if hero.cooldown <= 0 {
                    hero.burst = 6
                }
            } else if hero.cooldown <= 0 {
                hero.cooldown = hero.id == .claude ? 0.85 : hero.id == .grok ? 0.09 : 0.32
                attack(hero, toward: aimPoint, target: hero.target, duelist: isDuel ? hero : nil, isMock: false)
            }
        }
        if offset.length > range * 1.15 { return aim * speed }
        if offset.length < range * 0.55 { return aim * (-speed * 0.9) }
        return aim.rotated(by: .pi / 2) * (speed * 0.45 * hero.strafe)
    }

    func stun(_ hero: Hero, from direction: CGVector, line: String? = nil) {
        guard hero.stun <= 0, time >= hero.safeUntil else { return }
        hero.stun = 0.6
        hero.safeUntil = time + 2.4
        if level.situation == .civilWar { teamScores[1 - team(of: hero)] += 1 }
        hero.spin = direction.dx < 0 ? 1 : -1
        hero.velocity = direction * (px * 70)
        hero.lift = px * 80
        hero.height = max(hero.height, 1)
        hero.flash = 0.08
        hero.burst = 0
        sparks(at: hero.node.position + CGVector(dx: 0, dy: px * 5), color: hero.art.tint, count: 6)
        if let line { say(hero, line) }
    }

    func hop(_ hero: Hero) {
        guard hero.height == 0 else { return }
        hero.lift = px * 110
        hero.height = 1
        hero.stretch = 0.25
    }

    // MARK: Weapons

    /// The basic attack of each hero. A mock attack hits nothing.
    private func attack(_ hero: Hero, toward point: CGPoint, target: Bug?, duelist: Hero?, isMock: Bool) {
        let origin = hero.node.position + CGVector(dx: hero.facing * px * 5, dy: px * 5 + hero.height)
        let aim = (point - origin).unit
        let reach = TimeInterval(point.distance(to: origin))
        var fired: [Shot] = []
        switch hero.id {
        case .claude:
            // A spread of sparks.
            for index in -2...2 {
                let velocity = aim.rotated(by: CGFloat(index) * 0.1 + .random(in: -0.03...0.03)) * (px * .random(in: 130...170))
                let core = SKSpriteNode(color: SKColor(rgb: 0xFFE9B0), size: CGSize(width: px * 1.4, height: px * 1.4))
                let shot = addShot(core, at: origin, velocity: velocity, life: 0.8, glow: 0xFF8A4C, glowSize: px * 8)
                shot.trail = 0xFF8A4C
                fired.append(shot)
            }
            muzzleFlash(at: origin, color: 0xFFD08A)
            hero.velocity = hero.velocity - aim * (px * 45)
            hero.stretch = -0.18
        case .codex:
            // Diff rounds: a green plus, then a red minus.
            let isPlus = hero.burst % 2 == 0
            let core = label(isPlus ? "+" : "-", color: isPlus ? 0x5CF0A0 : 0xFF6B6B, scale: textScale * 1.4)
            let velocity = aim.rotated(by: .random(in: -0.05...0.05)) * (px * 220)
            fired.append(addShot(core, at: origin, velocity: velocity, life: 0.7, glow: isPlus ? 0x3DDC84 : 0xFF4D4D, glowSize: px * 7))
            muzzleFlash(at: origin, color: 0xB8FFD8)
            hero.velocity = hero.velocity - aim * (px * 12)
            hero.stretch = -0.08
        case .pi:
            // Pi flings one of the digits that orbit it.
            guard let index = hero.haloReady.indices.first(where: { time >= hero.haloReady[$0] }) else { return }
            hero.haloReady[index] = time + 1.4
            let digit = String(Array("31415926")[index])
            let start = hero.node.position + CGVector(dx: hero.halo[index].position.x, dy: hero.halo[index].position.y)
            let shot = addShot(label(digit, color: 0xE2D4FF, scale: textScale * 1.3), at: start, velocity: aim * (px * 120), life: 1.6, glow: 0xB48CFF, glowSize: px * 8)
            shot.homing = target
            shot.trail = 0xB48CFF
            shot.damage = 2
            fired.append(shot)
        case .grok:
            // A short cone of fire.
            for _ in 0..<2 {
                let color: UInt32 = [0xFFF2A8, 0xFFB347, 0xFF6B2D].randomElement()!
                let core = SKSpriteNode(color: SKColor(rgb: color), size: CGSize(width: px * .random(in: 1.4...2.6), height: px * .random(in: 1.4...2.6)))
                core.blendMode = .add
                let velocity = aim.rotated(by: .random(in: -0.32...0.32)) * (px * .random(in: 55...95))
                let flame = addShot(core, at: origin, velocity: velocity, life: .random(in: 0.28...0.42), glow: 0xFF6B2D, glowSize: px * 9)
                flame.fizzles = false
                fired.append(flame)
            }
            hero.velocity = hero.velocity - aim * (px * 4)
        case .cursor:
            // Cursor has no gun. It clicks from where it stands.
            ring(at: point, radius: px * 9, color: 0xFFFFFF)
            floatText("click", at: point + CGVector(dx: .random(in: -px * 12...px * 12), dy: px * 8), color: 0xFFFFFF)
        }
        for shot in fired {
            shot.duelist = duelist
            shot.isMock = isMock
            if isMock { shot.life = min(shot.life, reach / TimeInterval(shot.velocity.length)) }
        }
    }

    @discardableResult
    private func addShot(_ core: SKSpriteNode, at point: CGPoint, velocity: CGVector, life: TimeInterval, glow: UInt32, glowSize: CGFloat) -> Shot {
        let node = SKNode()
        node.position = point
        node.zPosition = 20
        let halo = SKSpriteNode(texture: Pixels.glow, size: CGSize(width: glowSize, height: glowSize))
        halo.color = SKColor(rgb: glow)
        halo.colorBlendFactor = 1
        halo.blendMode = .add
        halo.alpha = 0.8
        node.addChild(halo)
        node.addChild(core)
        world.addChild(node)
        let shot = Shot(node: node, velocity: velocity, life: life, radius: px * 2.5)
        shots.append(shot)
        return shot
    }

    func updateShots(_ dt: TimeInterval) {
        let step = CGFloat(dt)
        for shot in shots {
            shot.life -= dt
            if let target = shot.homing, !target.isDead {
                let wanted = (target.node.position - shot.node.position).unit
                let heading = shot.velocity.unit
                shot.velocity = (heading + (wanted - heading) * min(1, 6 * step)).unit * shot.velocity.length
            }
            shot.node.position = shot.node.position + shot.velocity * step
            if let color = shot.trail {
                shot.trailIn -= dt
                if shot.trailIn <= 0 {
                    shot.trailIn = 0.03
                    let ember = bit(color: color, size: px, at: shot.node.position)
                    ember.zPosition = 19
                    ember.blendMode = .add
                    ember.run(.sequence([.group([.fadeOut(withDuration: 0.22), .scale(to: 0.3, duration: 0.22)]), .removeFromParent()]))
                }
            }
            guard !shot.isMock else { continue }
            let position = shot.node.position
            if let duelist = shot.duelist {
                let victim = heroes.first {
                    $0 !== duelist && $0.stun <= 0
                        && ($0.node.position + CGVector(dx: 0, dy: px * 5)).distance(to: position) < px * 7
                }
                if let victim {
                    stun(victim, from: shot.velocity.unit, line: Self.hurtLines.randomElement())
                    shot.life = 0
                }
            } else if let bug = bugs.first(where: { !$0.isDead && $0.node.position.distance(to: position) < shot.radius + $0.radius }) {
                damage(bug, shot.damage, from: shot.velocity.unit)
                shot.life = 0
            }
        }
        for shot in shots where shot.life <= 0 {
            if shot.fizzles { sparks(at: shot.node.position, color: shot.trail ?? 0xFFFFFF, count: 2, reach: 6) }
            shot.node.removeFromParent()
        }
        shots.removeAll { $0.life <= 0 }
    }

    /// Claude charges for a moment, then fires a beam through everything.
    private func ultrathink(_ hero: Hero, aim: CGVector) {
        hero.special = .random(in: 13...18)
        hero.mode = .busy(until: time + 1.3)
        say(hero, "ultrathink...")
        let charge = SKSpriteNode(texture: Pixels.glow, size: CGSize(width: px * 6, height: px * 6))
        charge.color = SKColor(rgb: 0xFF8A4C)
        charge.colorBlendFactor = 1
        charge.blendMode = .add
        charge.position = CGPoint(x: aim.dx * px * 7, y: px * 5)
        charge.run(.sequence([.scale(to: 5, duration: 0.9).eased(.easeIn), .removeFromParent()]))
        hero.node.addChild(charge)
        hero.node.run(.sequence([
            .wait(forDuration: 0.9),
            .run { [unowned self] in beam(from: hero, aim: aim) },
        ]))
    }

    private func beam(from hero: Hero, aim: CGVector) {
        let origin = hero.node.position + CGVector(dx: aim.dx * px * 7, dy: px * 5)
        let length = hypot(size.width, size.height)
        let layers: [(UInt32, CGFloat, SKBlendMode)] = [(0xFF7A3C, px * 10, .add), (0xFFF4E0, px * 2.5, .alpha)]
        for (color, width, blend) in layers {
            let ray = SKSpriteNode(color: SKColor(rgb: color), size: CGSize(width: length, height: width))
            ray.anchorPoint = CGPoint(x: 0, y: 0.5)
            ray.position = origin
            ray.zRotation = aim.angle
            ray.zPosition = 25
            ray.blendMode = blend
            ray.run(.sequence([.scaleY(to: 0, duration: 0.3).eased(.easeIn), .removeFromParent()]))
            world.addChild(ray)
        }
        for bug in bugs {
            let offset = bug.node.position - origin
            let along = offset.dx * aim.dx + offset.dy * aim.dy
            let across = abs(offset.dx * aim.dy - offset.dy * aim.dx)
            if along > 0, across < px * 6 + bug.radius { damage(bug, 6, from: aim, isHeavy: true) }
        }
        glow(at: origin, color: 0xFFB070, size: px * 44, life: 0.3)
        hero.velocity = hero.velocity - aim * (px * 95)
        hero.stretch = -0.3
        shake(7)
        freeze(0.05)
    }

    /// Codex lobs a patch that clears a circle.
    private func patchBomb(_ hero: Hero, at point: CGPoint) {
        hero.special = .random(in: 11...16)
        say(hero, "apply patch")
        let bomb = SKSpriteNode(color: SKColor(rgb: 0x3DDC84), size: CGSize(width: px * 4, height: px * 4))
        bomb.addChild(label("+", color: 0x0B3D24, scale: textScale))
        let start = hero.node.position + CGVector(dx: 0, dy: px * 6)
        let arc = px * 28
        bomb.position = start
        bomb.zPosition = 26
        let flight = SKAction.customAction(withDuration: 0.6) { node, elapsed in
            let progress = elapsed / 0.6
            node.position = CGPoint(
                x: start.x + (point.x - start.x) * progress,
                y: start.y + (point.y - start.y) * progress + sin(progress * .pi) * arc)
            node.zRotation = progress * 9
        }
        bomb.run(.sequence([
            flight,
            .run { [unowned self] in
                explode(at: point, color: 0x3DDC84, scale: 2.4)
                ring(at: point, radius: px * 22, color: 0x3DDC84)
                for bug in bugs where bug.node.position.distance(to: point) < px * 22 + bug.radius {
                    damage(bug, 4, from: (bug.node.position - point).unit, isHeavy: true)
                }
                floatText("patched", at: point + CGVector(dx: 0, dy: px * 10), color: 0x5CF0A0)
                shake(4)
            },
            .removeFromParent(),
        ]))
        world.addChild(bomb)
    }

    /// Pi releases three rings of digits.
    private func fullCircle(_ hero: Hero) {
        hero.special = .random(in: 12...17)
        hero.mode = .busy(until: time + 0.8)
        say(hero, "3.14159...")
        let digits = Array("314159265358979323846264")
        for wave in 0..<3 {
            hero.node.run(.sequence([
                .wait(forDuration: Double(wave) * 0.18),
                .run { [unowned self] in
                    let origin = hero.node.position + CGVector(dx: 0, dy: px * 6)
                    for index in 0..<12 {
                        let angle = CGFloat(index) / 12 * 2 * .pi + CGFloat(wave) * 0.26
                        let core = label(String(digits[(wave * 12 + index) % digits.count]), color: 0xE2D4FF, scale: textScale * 1.3)
                        let shot = addShot(core, at: origin, velocity: CGVector(angle: angle) * (px * 95), life: 1.3, glow: 0xB48CFF, glowSize: px * 7)
                        shot.damage = 2
                    }
                    ring(at: origin, radius: px * 8, color: 0xB48CFF)
                    hero.stretch = 0.2
                },
            ]))
        }
    }

    /// Grok launches a rocket. It comes down on the target: a rapid unscheduled disassembly.
    private func rocketStrike(_ hero: Hero, at point: CGPoint) {
        hero.special = .random(in: 12...17)
        hero.mode = .busy(until: time + 0.7)
        say(hero, "to the moon")
        let texture = HeroArt.rocket
        let rocket = SKSpriteNode(texture: texture, size: CGSize(width: texture.size().width * px, height: texture.size().height * px))
        rocket.position = hero.node.position + CGVector(dx: 0, dy: px * 8)
        rocket.zPosition = 36
        let top = size.height + px * 20
        dust(at: hero.node.position)
        glow(at: rocket.position, color: 0xFFB347, size: px * 20, life: 0.4)
        rocket.run(.sequence([
            .move(to: CGPoint(x: rocket.position.x, y: top), duration: 0.55).eased(.easeIn),
            .run { [unowned rocket] in
                rocket.position = CGPoint(x: point.x, y: top)
                rocket.zRotation = .pi
            },
            .wait(forDuration: 0.35),
            .move(to: point, duration: 0.4).eased(.easeIn),
            .run { [unowned self] in
                explode(at: point, color: 0xFF8A4C, scale: 3)
                ring(at: point, radius: px * 26, color: 0xFFD08A)
                for bug in bugs where bug.node.position.distance(to: point) < px * 26 + bug.radius {
                    damage(bug, 6, from: (bug.node.position - point).unit, isHeavy: true)
                }
                floatText("rud", at: point + CGVector(dx: 0, dy: px * 10), color: 0xFFD08A)
                shake(6)
                freeze(0.05)
            },
            .removeFromParent(),
        ]))
        world.addChild(rocket)
    }

    /// Cursor drags a selection over a group of bugs and deletes it.
    private func selectAll(_ hero: Hero) {
        guard let anchor = hero.target?.node.position else { return }
        hero.special = .random(in: 12...17)
        hero.mode = .busy(until: time + 1)
        say(hero, "select all")
        let rect = CGRect(x: anchor.x - px * 30, y: anchor.y - px * 20, width: px * 60, height: px * 40)
        let marquee = SKNode()
        marquee.zPosition = 27
        let fill = SKSpriteNode(color: SKColor(rgb: 0x4DA3FF, alpha: 0.14), size: .zero)
        fill.anchorPoint = CGPoint(x: 0, y: 1)
        fill.position = CGPoint(x: rect.minX, y: rect.maxY)
        let stroke = SKShapeNode()
        stroke.strokeColor = .white
        stroke.lineWidth = px * 0.7
        stroke.isAntialiased = false
        marquee.addChild(fill)
        marquee.addChild(stroke)
        let dash = px * 2
        marquee.run(.sequence([
            .customAction(withDuration: 0.75) { _, elapsed in
                // The marquee grows from its top left corner, then its dashes march.
                let grow = min(elapsed / 0.3, 1)
                let current = CGRect(x: rect.minX, y: rect.maxY - rect.height * grow, width: rect.width * grow, height: rect.height * grow)
                fill.size = current.size
                stroke.path = CGPath(rect: current, transform: nil).copy(dashingWithPhase: elapsed * dash * 12, lengths: [dash, dash])
            },
            .run { [unowned self] in
                for bug in bugs where rect.contains(bug.node.position) {
                    damage(bug, bug.kind == .boss ? 8 : 99, from: CGVector(dx: 0, dy: 1))
                }
                floatText("deleted", at: CGPoint(x: rect.midX, y: rect.maxY + px * 4), color: 0x9CCBFF)
                shake(3)
            },
            .fadeOut(withDuration: 0.15),
            .removeFromParent(),
        ]))
        world.addChild(marquee)
    }

    // MARK: Bugs

    func update(_ bug: Bug, _ dt: TimeInterval) {
        let step = CGFloat(dt)
        bug.flash -= dt
        bug.biteIn -= dt
        bug.actIn -= dt
        let position = bug.node.position
        var walk = CGVector.zero

        switch bug.kind {
        case .glitch:
            bug.sprite.texture = bug.flash > 0 ? bug.white : bug.frames[Int(time * 14) % bug.frames.count]
            if bug.actIn <= 0 {
                // The glitch does not walk. It jumps toward the nearest hero.
                bug.actIn = .random(in: 0.7...1.3)
                let prey = heroes.filter { isAwake($0) }.min {
                    $0.node.position.distance(to: position) < $1.node.position.distance(to: position)
                }
                let toward = prey.map { ($0.node.position - position).unit } ?? CGVector(angle: .random(in: 0...6.28))
                for color in [0x00F0FF, 0xFF2BD6] as [UInt32] {
                    let ghost = SKSpriteNode(texture: bug.white, size: bug.sprite.size)
                    ghost.color = SKColor(rgb: color)
                    ghost.colorBlendFactor = 1
                    ghost.blendMode = .add
                    ghost.position = position + CGVector(dx: color == 0x00F0FF ? -px : px, dy: 0)
                    ghost.zPosition = 9
                    ghost.run(.sequence([.fadeOut(withDuration: 0.25), .removeFromParent()]))
                    world.addChild(ghost)
                }
                bug.node.position = clamped(position + toward.rotated(by: .random(in: -0.8...0.8)) * (px * .random(in: 14...30)))
            }
        case .beetle, .boss:
            let speed = px * (bug.kind == .boss ? 9 : 17) * speedScale * bug.speedScale
            if let latch = bug.latchPoint {
                // The beetle sits on the clock and nibbles.
                bug.sprite.zRotation = sin(CGFloat(time) * 20 + latch.x) * 0.25
                bug.crawled += px * 6 * step
            } else {
                var goal = clockCenter
                if bug.kind == .boss {
                    goal = CGPoint(x: size.width / 2, y: size.height * 0.45)
                } else if !bug.seeksClock {
                    if bug.prey == nil || !isAwake(bug.prey!) { bug.prey = heroes.filter { isAwake($0) }.randomElement() }
                    goal = bug.prey?.node.position ?? clockCenter
                }
                let toGoal = goal - position
                if bug.seeksClock, abs(toGoal.dx) < clockSize.width / 2, abs(toGoal.dy) < clockSize.height / 2, Int.random(in: 0..<30) == 0 {
                    bug.latchPoint = position
                } else if toGoal.length > px * 4 {
                    bug.heading = toGoal.unit.rotated(by: sin(CGFloat(time) * 5 + position.y * 0.02) * 0.5)
                    walk = bug.heading * speed
                    bug.crawled += speed * step
                }
                bug.sprite.zRotation = bug.kind == .boss ? 0 : bug.heading.angle - .pi / 2
            }
            bug.sprite.texture = bug.flash > 0 ? bug.white : bug.frames[Int(bug.crawled / (px * 2)) % 2]
            if bug.kind == .boss, bug.actIn <= 0 {
                bug.actIn = 2.6
                for _ in 0..<2 {
                    spawn(.beetle, at: position + CGVector(angle: .random(in: 0...6.28)) * (px * 14))
                }
                shake(2)
            }
        }

        bug.knock = bug.knock * CGFloat(pow(0.002, dt))
        var moved = bug.node.position + (walk + bug.knock) * step
        if bug.kind != .boss, bug.latchPoint == nil { moved = avoidingObstacles(moved, radius: bug.radius) }
        bug.node.position = clamped(moved)
        bug.node.zPosition = 9 + (1 - bug.node.position.y / size.height)

        if bug.biteIn <= 0 {
            let victim = heroes.first {
                isAwake($0) && $0.stun <= 0 && $0.height < px * 4
                    && $0.node.position.distance(to: bug.node.position) < bug.radius + px * 5
            }
            if let victim {
                bug.biteIn = 2.5
                stun(victim, from: (victim.node.position - bug.node.position).unit, line: Bool.random() ? Self.hurtLines.randomElement() : nil)
            }
        }
    }

    func damage(_ bug: Bug, _ amount: Int, from direction: CGVector, isHeavy: Bool = false) {
        guard !bug.isDead else { return }
        bug.hp -= amount
        // The boss takes hits all the time. It flashes at most four times a second.
        if bug.kind != .boss || bug.flash < -0.18 { bug.flash = 0.07 }
        bug.latchPoint = nil
        bug.knock = direction * (px * (bug.kind == .boss ? 8 : isHeavy ? 70 : 35))
        bug.bar?.xScale = CGFloat(max(bug.hp, 0)) / CGFloat(bug.maxHP)
        sparks(at: bug.node.position, color: bug.tint, count: bug.kind == .boss ? 5 : 3)
        guard bug.hp <= 0 else { return }

        bug.isDead = true
        bug.node.removeFromParent()
        let position = bug.node.position
        guard bug.kind == .boss else {
            bugsFixed += 1
            if level.situation == .zombieProcesses, bug.kind == .beetle, !bug.isZombie, Int.random(in: 0..<10) < 6 {
                raiseZombie(at: position)
            }
            explode(at: position, color: bug.tint, scale: 1)
            splat(at: position, color: bug.tint)
            shake(isHeavy ? 3 : 1.2)
            if isHeavy { freeze(0.03) }
            return
        }
        bugsFixed += 50
        banner("conflict resolved", color: 0x3DDC84)
        for index in 0..<9 {
            world.run(.sequence([
                .wait(forDuration: Double(index) * 0.11),
                .run { [unowned self] in
                    let offset = CGVector(dx: .random(in: -px * 16...px * 16), dy: .random(in: -px * 12...px * 12))
                    explode(at: position + offset, color: [0xFF5C5C, 0x3DDC84, 0xFFD23F].randomElement()!, scale: 2.2)
                    shake(6)
                },
            ]))
        }
        freeze(0.12)
        for hero in heroes { hop(hero) }
    }

    // MARK: Effects

    @discardableResult
    func bit(color: UInt32, size: CGFloat, at point: CGPoint) -> SKSpriteNode {
        let bit = SKSpriteNode(color: SKColor(rgb: color), size: CGSize(width: size, height: size))
        bit.position = point
        bit.zPosition = 30
        world.addChild(bit)
        return bit
    }

    func label(_ text: String, color: UInt32, scale: CGFloat) -> SKSpriteNode {
        let texture = Pixels.text(text)
        let label = SKSpriteNode(texture: texture, size: CGSize(width: texture.size().width * scale, height: texture.size().height * scale))
        label.color = SKColor(rgb: color)
        label.colorBlendFactor = 1
        return label
    }

    func sparks(at point: CGPoint, color: UInt32, count: Int, reach: CGFloat = 12) {
        for _ in 0..<count {
            let spark = bit(color: Bool.random() ? color : 0xFFFFFF, size: px * .random(in: 0.7...1.3), at: point)
            spark.blendMode = .add
            spark.run(.sequence([
                .group([
                    .move(by: CGVector(angle: .random(in: 0...(2 * .pi))) * (px * .random(in: reach * 0.4...reach)), duration: 0.35).eased(),
                    .sequence([.wait(forDuration: 0.15), .fadeOut(withDuration: 0.2)]),
                ]),
                .removeFromParent(),
            ]))
        }
    }

    func glow(at point: CGPoint, color: UInt32, size: CGFloat, life: TimeInterval) {
        let halo = SKSpriteNode(texture: Pixels.glow, size: CGSize(width: size, height: size))
        halo.color = SKColor(rgb: color)
        halo.colorBlendFactor = 1
        halo.blendMode = .add
        halo.position = point
        halo.zPosition = 24
        halo.run(.sequence([.fadeOut(withDuration: life), .removeFromParent()]))
        world.addChild(halo)
    }

    func ring(at point: CGPoint, radius: CGFloat, color: UInt32) {
        let ring = SKSpriteNode(texture: Pixels.ring, size: CGSize(width: px * 4, height: px * 4))
        ring.color = SKColor(rgb: color)
        ring.colorBlendFactor = 1
        ring.position = point
        ring.zPosition = 29
        ring.run(.sequence([
            .group([
                .scale(to: radius * 2 / (px * 4), duration: 0.28).eased(),
                .sequence([.wait(forDuration: 0.14), .fadeOut(withDuration: 0.14)]),
            ]),
            .removeFromParent(),
        ]))
        world.addChild(ring)
    }

    func explode(at point: CGPoint, color: UInt32, scale: CGFloat) {
        let flash = SKSpriteNode(texture: Pixels.disc, size: CGSize(width: px * 5 * scale, height: px * 5 * scale))
        flash.position = point
        flash.zPosition = 31
        flash.run(.sequence([
            .group([.scale(to: 1.8, duration: 0.09), .sequence([.wait(forDuration: 0.05), .fadeOut(withDuration: 0.05)])]),
            .removeFromParent(),
        ]))
        world.addChild(flash)
        ring(at: point, radius: px * 9 * scale, color: color)
        sparks(at: point, color: color, count: Int(7 * scale), reach: 14 * scale)
        glow(at: point, color: color, size: px * 26 * scale, life: 0.35)
        for _ in 0..<Int(3 * scale) {
            let puff = bit(color: 0x6B6878, size: px * .random(in: 1.5...2.5), at: point + CGVector(dx: .random(in: -px * 3...px * 3), dy: 0))
            puff.alpha = 0.5
            puff.zPosition = 28
            puff.run(.sequence([
                .group([
                    .moveBy(x: .random(in: -px * 4...px * 4), y: px * 10, duration: 0.9).eased(),
                    .fadeOut(withDuration: 0.9),
                    .scale(to: 0.4, duration: 0.9),
                ]),
                .removeFromParent(),
            ]))
        }
    }

    func dust(at point: CGPoint) {
        for side in [-1, 1] as [CGFloat] {
            let puff = bit(color: 0xB9B6C4, size: px, at: point)
            puff.alpha = 0.5
            puff.zPosition = 8
            puff.run(.sequence([
                .group([.moveBy(x: side * px * 5, y: px * 2, duration: 0.3).eased(), .fadeOut(withDuration: 0.3)]),
                .removeFromParent(),
            ]))
        }
    }

    /// A dead bug leaves a stain that fades slowly.
    func splat(at point: CGPoint, color: UInt32) {
        for _ in 0..<5 {
            let drop = bit(color: color, size: px * .random(in: 0.8...1.6), at: point + CGVector(dx: .random(in: -px * 4...px * 4), dy: .random(in: -px * 4...px * 4)))
            drop.alpha = 0.3
            drop.zPosition = 1
            drop.run(.sequence([.wait(forDuration: 8), .fadeOut(withDuration: 10), .removeFromParent()]))
        }
    }

    func muzzleFlash(at point: CGPoint, color: UInt32) {
        let flash = bit(color: 0xFFFFFF, size: px * 3, at: point)
        flash.zRotation = .pi / 4
        flash.zPosition = 26
        flash.blendMode = .add
        flash.run(.sequence([.scale(to: 0.2, duration: 0.07), .removeFromParent()]))
        glow(at: point, color: color, size: px * 14, life: 0.12)
    }

    private func afterimage(_ hero: Hero) {
        let ghost = SKSpriteNode(texture: hero.body.texture, size: hero.body.size)
        ghost.anchorPoint = CGPoint(x: 0.5, y: 0)
        ghost.xScale = hero.facing
        ghost.position = hero.node.position
        ghost.zPosition = 9
        ghost.alpha = 0.4
        ghost.run(.sequence([.fadeOut(withDuration: 0.2), .removeFromParent()]))
        world.addChild(ghost)
    }

    func say(_ hero: Hero, _ text: String) {
        hero.node.childNode(withName: "bubble")?.removeFromParent()
        let line = label(text, color: 0xFFFFFF, scale: textScale)
        let bubble = SKSpriteNode(
            color: SKColor(rgb: Pixels.ink, alpha: 0.85),
            size: CGSize(width: line.size.width + textScale * 6, height: line.size.height + textScale * 4))
        bubble.name = "bubble"
        bubble.position = CGPoint(x: 0, y: hero.body.size.height + px * 5)
        bubble.zPosition = 40
        bubble.addChild(line)
        let tail = SKSpriteNode(color: bubble.color, size: CGSize(width: textScale * 2, height: textScale * 2))
        tail.position = CGPoint(x: 0, y: -bubble.size.height / 2 - textScale)
        bubble.addChild(tail)
        bubble.setScale(0.5)
        bubble.run(.sequence([
            .scale(to: 1.12, duration: 0.08),
            .scale(to: 1, duration: 0.06),
            .wait(forDuration: 1.5),
            .fadeOut(withDuration: 0.25),
            .removeFromParent(),
        ]))
        hero.node.addChild(bubble)
    }

    func floatText(_ text: String, at point: CGPoint, color: UInt32) {
        let line = label(text, color: color, scale: textScale)
        line.position = point
        line.zPosition = 41
        line.run(.sequence([
            .group([.moveBy(x: 0, y: px * 9, duration: 0.8).eased(), .sequence([.wait(forDuration: 0.4), .fadeOut(withDuration: 0.4)])]),
            .removeFromParent(),
        ]))
        world.addChild(line)
    }

    func banner(_ text: String, color: UInt32) {
        hud.childNode(withName: "banner")?.removeFromParent()
        let line = label(text, color: color, scale: textScale * 3)
        line.name = "banner"
        line.position = CGPoint(x: size.width / 2, y: size.height * 0.36)
        line.setScale(0.3)
        line.run(.sequence([
            .scale(to: 1.15, duration: 0.12),
            .scale(to: 1, duration: 0.08),
            .repeat(.sequence([.fadeAlpha(to: 0.35, duration: 0.18), .fadeAlpha(to: 1, duration: 0.18)]), count: 4),
            .fadeOut(withDuration: 0.3),
            .removeFromParent(),
        ]))
        hud.addChild(line)
    }
}
