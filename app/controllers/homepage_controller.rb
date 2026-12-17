class HomepageController < ApplicationController
  COUNTS_CACHE_EXPIRES_IN = 1.hour

  def index

  end

  # published Works and Collections, cached since it scans kithe_models
  def published_items_count
    Rails.cache.fetch("homepage/published_items_count", expires_in: COUNTS_CACHE_EXPIRES_IN) do
      Kithe::Model.where(published: true, type: ['Work', 'Collection']).count
    end
  end
  helper_method :published_items_count

  # published members of OH collection, same as OH splash page count; 0 if none
  def oral_histories_count
    oh_collection_id = ScihistDigicoll::Env.lookup(:oral_history_collection_id)
    return 0 if oh_collection_id.blank?

    Rails.cache.fetch("homepage/oral_histories_count", expires_in: COUNTS_CACHE_EXPIRES_IN) do
      Kithe::Model.where(published: true).joins(:contained_by).where(contained_by: { friendlier_id: oh_collection_id }).count
    end
  end
  helper_method :oral_histories_count


  def featured_collection_image_link(work_id, title)
    work = Work.find_by_friendlier_id(work_id)
    return  view_context.link_to(title, "#") if work.nil?
    view_context.link_to(title, work_path(work_id))
  end
  helper_method :featured_collection_image_link

end