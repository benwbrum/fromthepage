FactoryBot.define do
  factory :segmentation_run do
    work
    user { work.owner }
    model { SegmentationRun::MODEL }
    thinking_level { SegmentationRun::THINKING_LEVEL }
    title_instructions { Segmentation::Lib::PromptBuilder::DEFAULT_INSTRUCTIONS }
    status { :waiting }
  end
end
