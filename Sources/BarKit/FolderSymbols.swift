/// 폴더 아이콘으로 고를 수 있는 SF Symbol 한 묶음.
public struct SymbolGroup: Identifiable, Sendable {
    public let name: String
    /// 첫째 것이 묶음을 나타낸다.
    public let symbols: [String]
    public var id: String { name }

    init(_ name: String, _ symbols: String) {
        self.name = name
        self.symbols = symbols.split(whereSeparator: \.isWhitespace).map(String.init)
    }
}

extension Folder {
    /// 폴더 아이콘으로 고를 수 있는 SF Symbol. 묶음마다 아홉 개씩 다섯 줄이고, 테두리와 채움은 나란히 놓는다.
    public static let symbolGroups = [
        SymbolGroup("기본", """
            folder folder.fill tray.full tray.full.fill archivebox archivebox.fill shippingbox shippingbox.fill link
            gearshape gearshape.fill house house.fill star star.fill heart heart.fill magnifyingglass
            bookmark bookmark.fill tag tag.fill flag flag.fill pin pin.fill paperclip
            bell bell.fill lock lock.fill key key.fill trash trash.fill power
            square.grid.2x2 square.grid.2x2.fill circle.grid.2x2 circle.grid.2x2.fill square.stack square.stack.fill list.bullet line.3.horizontal ellipsis
            """),
        SymbolGroup("설정과 도구", """
            gearshape gearshape.fill gearshape.2 gearshape.2.fill gear gearshape.circle gearshape.circle.fill gear.badge.checkmark gearshape.arrow.triangle.2.circlepath
            slider.horizontal.3 slider.vertical.3 switch.2 dial.medium dial.medium.fill lightswitch.on lightswitch.on.fill cable.connector powerplug
            wrench.adjustable wrench.adjustable.fill wrench.and.screwdriver wrench.and.screwdriver.fill hammer hammer.fill screwdriver screwdriver.fill scissors
            paintbrush paintbrush.fill paintbrush.pointed paintbrush.pointed.fill paintpalette paintpalette.fill eyedropper eyedropper.halffull wand.and.stars
            ruler ruler.fill pencil.and.ruler pencil.and.ruler.fill level level.fill flashlight.on.fill bandage bandage.fill
            """),
        SymbolGroup("개발과 컴퓨터", """
            terminal terminal.fill chevron.left.forwardslash.chevron.right curlybraces ladybug ladybug.fill cpu cpu.fill command
            memorychip memorychip.fill server.rack externaldrive externaldrive.fill internaldrive internaldrive.fill cylinder.split.1x2 cylinder.split.1x2.fill
            network globe wifi antenna.radiowaves.left.and.right cube cube.fill cube.transparent arrow.triangle.branch point.3.connected.trianglepath.dotted
            desktopcomputer laptopcomputer display keyboard keyboard.fill computermouse computermouse.fill printer printer.fill
            iphone applewatch airpods number at option qrcode barcode doc.badge.gearshape
            """),
        SymbolGroup("AI와 과학", """
            sparkles sparkle wand.and.rays brain brain.fill brain.head.profile brain.head.profile.fill atom infinity
            lightbulb lightbulb.fill bolt bolt.fill eye eye.fill text.bubble text.bubble.fill sparkle.magnifyingglass
            puzzlepiece puzzlepiece.fill puzzlepiece.extension puzzlepiece.extension.fill testtube.2 flask flask.fill microbe microbe.fill
            function sum x.squareroot percent plus.forwardslash.minus compass.drawing scalemass scalemass.fill waveform.path
            fossil.shell fossil.shell.fill globe.desk globe.desk.fill moonphase.waxing.crescent aqi.medium chart.dots.scatter staroflife staroflife.fill
            """),
        SymbolGroup("상태와 시스템", """
            gauge gauge.with.dots.needle.67percent speedometer chart.bar chart.bar.fill chart.pie chart.pie.fill chart.line.uptrend.xyaxis waveform.path.ecg
            thermometer.medium fan fan.fill battery.100 battery.50 powerplug powerplug.fill clock clock.fill
            alarm alarm.fill timer stopwatch stopwatch.fill hourglass shield shield.fill bell.badge
            lock.shield lock.shield.fill checkmark.shield checkmark.shield.fill cloud cloud.fill arrow.clockwise arrow.triangle.2.circlepath bell.badge.fill
            arrow.down.circle arrow.down.circle.fill arrow.up.circle arrow.up.circle.fill square.and.arrow.down square.and.arrow.down.fill square.and.arrow.up square.and.arrow.up.fill bell.slash
            """),
        SymbolGroup("대화와 사람", """
            message bubble.left bubble.left.fill bubble.left.and.bubble.right bubble.left.and.bubble.right.fill quote.bubble quote.bubble.fill ellipsis.bubble ellipsis.bubble.fill
            envelope envelope.fill envelope.open envelope.open.fill paperplane paperplane.fill phone phone.fill video
            megaphone megaphone.fill captions.bubble captions.bubble.fill exclamationmark.bubble exclamationmark.bubble.fill person.wave.2 person.wave.2.fill figure.wave
            person person.fill person.2 person.2.fill person.3 person.3.fill person.crop.circle person.crop.circle.fill figure.2
            hand.thumbsup hand.thumbsup.fill hand.raised hand.raised.fill hand.wave hand.wave.fill face.smiling face.smiling.inverse figure.2.and.child.holdinghands
            """),
        SymbolGroup("문서와 일", """
            doc.text doc.text.fill doc doc.fill doc.on.doc doc.on.doc.fill note.text scroll scroll.fill
            book book.fill book.closed book.closed.fill books.vertical books.vertical.fill newspaper newspaper.fill calendar
            pencil square.and.pencil highlighter signature textformat clipboard clipboard.fill list.clipboard list.clipboard.fill
            checklist tablecells tablecells.fill briefcase briefcase.fill suitcase suitcase.fill building.columns building.columns.fill
            building.2 building.2.fill graduationcap graduationcap.fill backpack backpack.fill menucard menucard.fill studentdesk
            """),
        SymbolGroup("음악과 영상", """
            music.note music.note.list music.mic headphones speaker.wave.2 speaker.wave.2.fill mic mic.fill waveform
            pianokeys guitars guitars.fill radio radio.fill hifispeaker hifispeaker.fill opticaldisc opticaldisc.fill
            play play.fill play.circle play.circle.fill play.rectangle play.rectangle.fill pause.fill recordingtape metronome
            film film.fill movieclapper movieclapper.fill tv tv.fill web.camera web.camera.fill popcorn
            camera camera.fill photo photo.fill photo.on.rectangle theatermasks theatermasks.fill ticket ticket.fill
            """),
        SymbolGroup("놀이와 운동", """
            gamecontroller gamecontroller.fill arcade.stick dice dice.fill die.face.5 die.face.5.fill target scope
            trophy trophy.fill medal medal.fill crown crown.fill flag.checkered balloon balloon.fill
            party.popper party.popper.fill suit.spade.fill suit.club.fill suit.heart.fill suit.diamond.fill figure.run figure.walk figure.yoga
            figure.pool.swim figure.hiking dumbbell dumbbell.fill soccerball basketball basketball.fill baseball baseball.fill
            volleyball volleyball.fill football football.fill tennis.racket tennisball tennisball.fill skateboard surfboard
            """),
        SymbolGroup("생활", """
            cart cart.fill bag bag.fill basket basket.fill creditcard creditcard.fill gift
            gift.fill wonsign.circle wonsign.circle.fill dollarsign.circle dollarsign.circle.fill bitcoinsign.circle bitcoinsign.circle.fill tshirt tshirt.fill
            cup.and.saucer cup.and.saucer.fill mug mug.fill fork.knife wineglass wineglass.fill birthday.cake birthday.cake.fill
            bed.double bed.double.fill sofa sofa.fill washer washer.fill lamp.desk lamp.desk.fill umbrella
            umbrella.fill eyeglasses sunglasses cross.case cross.case.fill pills pills.fill stethoscope takeoutbag.and.cup.and.straw
            """),
        SymbolGroup("장소와 이동", """
            map map.fill mappin.and.ellipse mappin.circle mappin.circle.fill location location.fill binoculars binoculars.fill
            car car.fill bus bus.fill tram tram.fill truck.box truck.box.fill fuelpump
            fuelpump.fill bicycle scooter airplane airplane.departure sailboat sailboat.fill ferry ferry.fill
            tent tent.fill storefront storefront.fill building building.fill house.lodge house.lodge.fill signpost.right
            signpost.right.fill beach.umbrella beach.umbrella.fill globe.asia.australia globe.asia.australia.fill road.lanes parkingsign.circle suitcase.rolling suitcase.rolling.fill
            """),
        SymbolGroup("날씨와 자연", """
            sun.max sun.max.fill moon moon.fill moon.stars moon.stars.fill cloud.sun cloud.sun.fill rainbow
            cloud.rain cloud.rain.fill snowflake wind drop drop.fill flame flame.fill tornado
            leaf leaf.fill tree tree.fill mountain.2 mountain.2.fill pawprint pawprint.fill camera.macro
            cat cat.fill dog dog.fill hare hare.fill tortoise tortoise.fill carrot
            bird bird.fill fish fish.fill lizard lizard.fill ant ant.fill carrot.fill
            """),
        SymbolGroup("모양과 기호", """
            circle circle.fill square square.fill triangle triangle.fill diamond diamond.fill asterisk
            hexagon hexagon.fill pentagon pentagon.fill seal seal.fill capsule capsule.fill burst
            app app.fill square.on.square circle.hexagongrid circle.hexagongrid.fill square.3.layers.3d circle.lefthalf.filled checkmark.circle checkmark.circle.fill
            plus.circle plus.circle.fill info.circle info.circle.fill questionmark.circle questionmark.circle.fill exclamationmark.triangle exclamationmark.triangle.fill ellipsis.circle
            1.circle 2.circle 3.circle 1.circle.fill 2.circle.fill 3.circle.fill a.circle.fill b.circle.fill c.circle.fill
            """),
    ]
}
