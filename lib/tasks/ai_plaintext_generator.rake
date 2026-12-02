require 'alto_transformer'
namespace :fromthepage do
  desc 'Generate AI Plaintext for Pages from ALTO XML'
  task :generate_ai_plaintext, [:work_id] => :environment do |t, args|
    # take a work ID/slug as an argument
    if args.work_id.match(/^\d+$/)
      work = Work.find args.work_id.to_i
    else
      work = Work.find_by_slug args.work_id
    end

    work.pages.each do |page|
      # check to see if ALTO XML exists
      if page.has_alto?
        # if it does, read the ALTO XML and generate AI Plaintext
        raw_alto = page.alto_xml
        plaintext = generate_plaintext(raw_alto)
        if !plaintext.blank?
          # save the plaintext
          new_plaintext = generate_plaintext(raw_alto)
          page.alto_transcription.update!(source_text: new_plaintext || '', status: :finished)
        end
      end
    end
  end

  desc 'Update initial transcriptions from Alto XML'
  task :update_transcription_from_alto, [:work_id] => :environment do |t, args|
    # take a work ID/slug as an argument
    if args.work_id.match(/^\d+$/)
      work = Work.find args.work_id.to_i
    else
      work = Work.find_by_slug args.work_id
    end

    work.pages.each do |page|
      # check to see if ALTO XML exists
      if page.has_alto?
        # if it does, read the ALTO XML and generate AI Plaintext
        raw_alto = page.alto_xml
        # convert the alto to plaintext, using the same method as when we ingest XML files
        plaintext = generate_plaintext(raw_alto)
        # do any additional processing here
        # save the plaintext without creating derivatives
        if !plaintext.blank?
          page.update_column(:source_text, plaintext)
        end
      end
    end
  end

  def generate_plaintext(raw_alto)
    # convert the alto to plaintext, using the same method as when we ingest XML files
    plaintext = AltoTransformer.plaintext_from_alto_xml(raw_alto)
    # some pages are blank, so they will have no word characters in the plaintext
    # we want to skip those pages
    return nil if !plaintext.match(/\w/m)

    plaintext
  end
end
