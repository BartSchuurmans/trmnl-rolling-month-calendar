# frozen_string_literal: true

# TRMNL.com's Home Assistant recipe through trmnlp's own pipeline (`trmnlp test`, run by
# `node preview/trmnlp.mjs --test`): polling the calendars, the serverless function's
# forecast call (transform.js), and the views in Firefox, against a fake Home Assistant
# and at a fixed time. The calendars are the sample ones (docs/sample-ha, copied next to
# this file as sample-ha/, answered for the requested dates); `trmnlp test --report` shows every screen drawn.
RSpec.describe 'Rolling Month Calendar (Home Assistant)' do
  HA = 'https://ha.example'
  TOKEN = 'test-token'
  # One week fits in these, and a one-week grid has no day-number line for the forecast
  NO_FORECAST = [%w[half_horizontal og_png], %w[half_horizontal og_plus], %w[quadrant og_png],
                 %w[quadrant og_plus]].freeze
  # Where a day has no room for a forecast's low, it wraps to a line its box hides on purpose
  CLIPPED = '.trmnl-weather'

  # Wednesday 7 October 2026, 08:00 in Amsterdam: the second week of the sample cycle
  let(:now) { '2026-10-07T06:00:00Z' }
  let(:custom_fields) do
    { ha_url: HA, ha_token: TOKEN, calendars: 'calendar.family,calendar.sara,calendar.mark',
      weather_entity: 'weather.forecast_home' }
  end
  let(:calendars) do
    lambda do |request|
      name = request[:url][%r{/api/calendars/([^?]+)}, 1]
      file = File.join(__dir__, 'sample-ha', name)
      next { status: 404, json: { message: 'Entity not found' } } unless File.exist?(file)

      # Only the requested window, as Home Assistant answers: the file runs to SAMPLE_HA_END
      from, to = %w[start end].map { |key| request[:url][/[?&]#{key}=([\d-]+)/, 1] }
      day = ->(at) { (at['dateTime'] || at['date'])[0, 10] }
      events = JSON.parse(File.read(file)).select { |e| day.(e['start']) < to && day.(e['end']) >= from }
      { json: events }
    end
  end
  let(:forecast) do
    { json: { changed_states: [], service_response: { 'weather.forecast_home' => { forecast: (0..9).map do |i|
      { condition: 'sunny', datetime: "#{Date.new(2026, 10, 7) + i}T12:00:00+00:00", temperature: 17 + i, templow: 5 }
    end } } } }
  end
  let(:mocks) do
    { "GET #{HA}/api/calendars/*" => calendars, "POST #{HA}/api/services/weather/get_forecasts*" => forecast }
  end

  def header(request, name) = request[:headers].find { |key, _| key.casecmp?(name) }&.last

  # trmnlp's own checks before publishing: every view on TRMNL's devices, each select field's
  # options and Home Assistant failing, without page errors or leaked values; the transform
  # without error, within TRMNL's limits. The examples below check what is drawn.
  it_behaves_like 'a publishable recipe'

  # The TRMNL Frame (31.5" Spectra 6) in its default palette, which trmnlp doesn't pick by
  # itself (upstream item 51)
  FRAME = { device: 'frame', palette: 'color-6a' }.freeze
  FRAME_SCREENS = [FRAME, FRAME.merge(orientation: :portrait)].freeze
  # The TRMNL OG B/W/R/Y (black, white, red and yellow inks)
  BWRY = { device: 'og_bwry' }.freeze

  TRMNLP::Testing::PUBLISHABLE_RECIPE_VIEWS.each do |view|
    # TRMNL's devices as trmnlp's publishable-recipe checks draw them: the OG at 1 and 2 bits
    # and the TRMNL X, in landscape and portrait; and the Frame and the OG B/W/R/Y
    (TRMNLP::Testing::PUBLISHABLE_RECIPE_SCREENS + FRAME_SCREENS + [BWRY]).each do |screen_options|
      device = screen_options[:device]
      name = [device, screen_options[:orientation]].compact.join(' ')
      it "draws the #{view} view on #{name} with events and the forecast" do
        screen = trmnl.render(view:, **screen_options, now:, custom_fields:, mocks:)

        expect(screen).to have_css('.trmnl-calendar')
        expect(screen).to have_text('Parent-teacher meeting')
        expect(screen).to have_css('.trmnl-weather') unless NO_FORECAST.include?([view, device])
        expect(screen).to have_no_text('Could not load')
        expect(screen).to have_no_overflow(except: CLIPPED)
      end
    end
  end

  # Events whose text is hardly lighter or darker than their fill, as [title, fill, text]
  UNREADABLE_EVENTS = <<~JS
    [...document.querySelectorAll('.mono-event')].map(function(el) {
      var title = el.querySelector('.mono-event-title') || el;
      var style = getComputedStyle(title), text = style.color;
      // a dither pattern (1-/2-bit, a tint on the Frame) mixes inks: the text needs its outline,
      // or to stand out from every ink in it (the Frame's purple: red and blue, white text)
      var box = getComputedStyle(el), patterned = /url\\(/.test(box.backgroundImage);
      var stroke = el.classList.contains('text-stroke') && style.getPropertyValue('--tn-text-stroke-color').trim();
      var fills = [box.backgroundColor];
      if (patterned && stroke) fills = [stroke];
      else if (patterned) {
        fills = (decodeURIComponent(box.backgroundImage).match(/<path\\b[^>]*>/g) || [])
          .map(function(path) { return (/\\bfill=['"]([^'"]+)['"]/.exec(path) || [0, 'black'])[1]; })
          .concat(/, 0\\)$/.test(box.backgroundColor) ? [] : [box.backgroundColor]);
      }
      var probe = document.createElement('span');
      title.appendChild(probe);
      var lum = function(c) {
        probe.style.color = c;
        var v = getComputedStyle(probe).color.match(/[\\d.]+/g).map(Number);
        return 0.299 * v[0] + 0.587 * v[1] + 0.114 * v[2];
      };
      var worst = fills.map(function(fill) { return [title.textContent, fill, text, Math.abs(lum(fill) - lum(text))]; })
        .sort(function(a, b) { return a[3] - b[3]; })[0];
      probe.remove();
      return worst;
    }).filter(function(e) { return e[3] < 100; }).map(function(e) { return e.slice(0, 3); })
  JS

  # TRMNL's themes (a device's or playlist item's Theme) restyle the framework's classes: Dark
  # paints bg--white black, so Mark's white calendar needs white text there
  TRMNLP::FrameworkVersion::THEMES.each_key do |theme|
    it "draws readable events in the #{theme} theme" do
      colors = custom_fields.merge(calendar_colors: 'gray-35,white,gray-60')
      screen = trmnl.render(device: 'v2', theme:, now:, custom_fields: colors, mocks:)

      expect(screen).to have_text('Parent-teacher meeting')
      expect(screen.evaluate(UNREADABLE_EVENTS)).to eq([])
      expect(screen).to have_no_overflow(except: CLIPPED)
    end
  end

  # Colour names print in the Frame's inks, greys and tints as patterns, which get the 1-bit
  # treatment (weekends shaded in the header only). With "Color style" on Filled events every
  # event is filled: plain text on an ink and on an even mix of two dark inks (purple-30),
  # outlined text on a pattern of a dark and a light ink (a grey); each stays readable
  it 'draws readable filled events in colour on the Frame' do
    colors = custom_fields.merge(calendar_colors: 'red,gray-35,purple-30', color_style: 'fill')
    screen = trmnl.render(**FRAME, now:, custom_fields: colors, mocks:)

    expect(screen).to have_text('Parent-teacher meeting')
    expect(screen).to have_css('.trmnl-calendar--patterned')
    expect(screen).to have_css('.mono-event--fill.bg--red', text: 'Parent-teacher meeting')
    expect(screen).to have_css('.mono-event.bg--gray-35.text-stroke.text-stroke--black')
    expect(screen).to have_no_css('.mono-event.bg--red.text-stroke')
    expect(screen).to have_css('.mono-event.bg--purple-30')
    expect(screen).to have_no_css('.mono-event.bg--purple-30.text-stroke')
    expect(screen.evaluate(UNREADABLE_EVENTS)).to eq([])
    expect(screen).to have_no_overflow(except: CLIPPED)
  end

  # ... and by default (Automatic: Bars and bands on the Frame) only all-day events and events over several days: a
  # timed event keeps black text on white, next to a bar in the calendar's colour, with an
  # edge where the colour is as light as the paper (yellow)
  it 'draws timed events with a bar in the colour on the Frame' do
    colors = custom_fields.merge(calendar_colors: 'red,yellow,purple-30')
    screen = trmnl.render(**FRAME, now:, custom_fields: colors, mocks:)

    expect(screen).to have_css('.mono-event--bar:has(.mono-event-bar.bg--red.trmnl-bar--ink)', text: 'Parent-teacher meeting')
    expect(screen).to have_no_css('.mono-event-bar.bg--red.trmnl-bar--edge')
    expect(screen).to have_css('.mono-event-bar.bg--yellow.trmnl-bar--ink.trmnl-bar--edge')
    expect(screen).to have_css('.mono-event-bar.bg--purple-30.trmnl-bar--ink')
    expect(screen).to have_no_css(".mono-event--bar[class*='bg--']")
    expect(screen).to have_css('.mono-event--fill.bg--red', text: 'Bin day')
    expect(screen.evaluate(UNREADABLE_EVENTS)).to eq([])
    expect(screen).to have_no_overflow(except: CLIPPED)
  end

  # The OG B/W/R/Y has inks for red and yellow only (the framework paints bg--blue red):
  # bars and bands there too, white text on red, black on yellow
  it 'draws timed events with a bar in the colour on the OG B/W/R/Y' do
    colors = custom_fields.merge(calendar_colors: 'red,yellow,black')
    screen = trmnl.render(**BWRY, now:, custom_fields: colors, mocks:)

    expect(screen).to have_css('.mono-event--bar:has(.mono-event-bar.bg--red.trmnl-bar--ink)', text: 'Parent-teacher meeting')
    expect(screen).to have_css('.mono-event-bar.bg--yellow.trmnl-bar--ink.trmnl-bar--edge')
    expect(screen).to have_css('.mono-event--fill.bg--red', text: 'Bin day')
    expect(screen.evaluate(UNREADABLE_EVENTS)).to eq([])
    expect(screen).to have_no_overflow(except: CLIPPED)
  end

  # On other screens Automatic fills every event, as ever; Bars and bands is there for the
  # choosing: clean text next to a bar in the grey or pattern, an edge around a white one
  %w[v2 og_png].each do |device|
    it "draws timed events with a bar in the colour on #{device} when Color style is Bars and bands" do
      colors = custom_fields.merge(calendar_colors: 'gray-35,white,gray-60')
      filled = trmnl.render(device:, now:, custom_fields: colors, mocks:)

      expect(filled).to have_css('.mono-event--fill.bg--gray-35', text: 'Parent-teacher meeting')
      expect(filled).to have_no_css('.trmnl-bar--ink')

      screen = trmnl.render(device:, now:, custom_fields: colors.merge(color_style: 'bars'), mocks:)

      expect(screen).to have_css('.mono-event--bar:has(.mono-event-bar.bg--gray-35.trmnl-bar--ink)', text: 'Parent-teacher meeting')
      expect(screen).to have_css('.mono-event-bar.bg--white.trmnl-bar--ink.trmnl-bar--edge')
      expect(screen).to have_no_css('.mono-event-bar.bg--gray-35.trmnl-bar--edge')
      expect(screen).to have_no_css(".mono-event--bar[class*='bg--']")
      expect(screen).to have_css('.mono-event--fill.bg--gray-35', text: 'Bin day')
      expect(screen).to have_no_overflow(except: CLIPPED)
    end
  end

  # Text Scale, which an owner picks per device or playlist item: the text grows, the grid stays
  %w[large xlarge].each do |text_scale|
    FRAME_SCREENS.each do |screen_options|
      it "draws the full view on frame #{screen_options[:orientation] || 'landscape'} at Text Scale #{text_scale}" do
        screen = trmnl.render(**screen_options, text_scale:, now:, custom_fields:, mocks:)

        expect(screen).to have_text('Parent-teacher meeting')
        expect(screen).to have_no_overflow(except: CLIPPED)
      end
    end
  end

  # Select fields only: 'a publishable recipe' already draws each boolean field on and off
  TRMNLP::Testing.option_field_values.reject { |_, values| values == %w[true false] }.each do |keyname, values|
    values.each do |value|
      it "draws the full view with #{keyname} set to #{value}" do
        screen = trmnl.render(device: 'v2', now:, mocks:, custom_fields: custom_fields.merge(keyname => value))

        expect(screen).to have_text('Parent-teacher meeting')
        expect(screen).to have_no_overflow(except: CLIPPED)
      end
    end
  end

  # Mark's gym, every Tuesday at 7, as his usual week, which also says Fridays: those
  # show the gym crossed out
  it "hides a calendar's usual week and crosses out a day off" do
    routine = custom_fields.merge(calendar_usual_week: '-,-,Tue 07:00-08:00 gym; Fri 07:00-08:00')
    screen = trmnl.render(device: 'v2', now:, mocks:, custom_fields: routine)

    expect(screen).to have_text('Parent-teacher meeting')
    expect(screen).to have_text('Offsite')
    expect(screen).to have_no_css('.mono-event:not(.trmnl-event--off)', text: 'Gym')
    expect(screen).to have_css('.trmnl-event--off', text: 'Gym')
    expect(trmnl.render(device: 'v2', now:, mocks:, custom_fields:)).to have_text('Gym')
  end

  TRMNLP::Testing::PUBLISHABLE_RECIPE_API_FAILURES.each do |failure, answer|
    it "says so when Home Assistant #{failure}" do
      screen = trmnl.render(device: 'v2', now:, custom_fields:, mocks: { '*' => answer })

      expect(screen).to have_css('.trmnl-calendar')
      expect(screen).to have_text('Could not load weather.forecast_home:')
      expect(screen).to have_no_text('HTTP 200')
    end
  end

  it 'polls each calendar from the week before today to six weeks ahead, with the token' do
    run = trmnl.transform(now:, custom_fields:, mocks:)
    polls = run.requests.select { it[:via] == :polling }

    expect(polls.map { it[:url] }).to eq(%w[family sara mark].map do |name|
      "#{HA}/api/calendars/calendar.#{name}?start=2026-09-30&end=2026-11-19"
    end)
    expect(polls.map { header(it, 'Authorization') }.uniq).to eq(["Bearer #{TOKEN}"])
  end

  it 'asks Home Assistant for the forecast and adds it last' do
    run = trmnl.transform(now:, custom_fields:, mocks:)
    call = run.requests.find { it[:method] == 'POST' }

    expect(call[:url]).to eq("#{HA}/api/services/weather/get_forecasts?return_response")
    expect(header(call, 'Authorization')).to eq("Bearer #{TOKEN}")
    expect(JSON.parse(call[:body])).to eq('entity_id' => 'weather.forecast_home', 'type' => 'daily')
    expect(run.data.keys).to include('IDX_0', 'IDX_1', 'IDX_2', 'IDX_3')
    expect(run.data.dig('IDX_3', 'service_response', 'weather.forecast_home', 'forecast').size).to eq(10)
  end

  it 'leaves the forecast out without a weather entity' do
    run = trmnl.transform(now:, custom_fields: custom_fields.merge(weather_entity: ''), mocks:)

    expect(run.requests.map { it[:method] }.uniq).to eq(['GET'])
    expect(run.data.keys.grep(/\AIDX_/)).to eq(%w[IDX_0 IDX_1 IDX_2])
  end

  it "still draws the calendars when the forecast doesn't come in time" do
    slow = mocks.merge("POST #{HA}/api/services/weather/get_forecasts*" => forecast.merge(delay: 6))
    screen = trmnl.render(device: 'v2', now:, custom_fields:, mocks: slow)

    expect(screen.result.requests.find { it[:method] == 'POST' }[:aborted]).to be(true)
    expect(screen).to have_text('Parent-teacher meeting')
    expect(screen).to have_text('Could not load weather.forecast_home: no answer')
    expect(screen).to have_no_problems
  end

  it 'adds the forecast after a single calendar' do
    screen = trmnl.render(device: 'v2', now:, mocks:, custom_fields: custom_fields.merge(calendars: 'calendar.family'))

    expect(screen).to have_text('Parent-teacher meeting')
    expect(screen).to have_css('.trmnl-weather')
    expect(screen).to have_no_problems
  end

  {
    'refuses the forecast' => { status: 400, json: { message: 'Entity not found' } },
    "can't be reached for the forecast" => { error: :reset },
  }.each do |what, answer|
    it "still draws the calendars when Home Assistant #{what}" do
      failing = mocks.merge("POST #{HA}/api/services/weather/get_forecasts*" => answer)
      screen = trmnl.render(device: 'v2', now:, custom_fields:, mocks: failing)

      expect(screen).to have_text('Parent-teacher meeting')
      expect(screen).to have_text('Could not load weather.forecast_home:')
      expect(screen).to have_text('Entity not found') if answer[:json]
      expect(screen).to have_no_problems
    end
  end

  it 'says which calendar Home Assistant refused' do
    screen = trmnl.render(device: 'v2', now:, mocks:,
                          custom_fields: custom_fields.merge(calendars: 'calendar.family,calendar.missing'))

    expect(screen).to have_text('Parent-teacher meeting')
    expect(screen).to have_text('Could not load')
    expect(screen).to have_no_problems
  end
end
