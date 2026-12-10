class DocumentSetsController < ApplicationController
  DEFAULT_WORKS_PER_PAGE = 15

  enforce_permission_checks
  # Every action calls require_permission, so the legacy visibility filter only gets in the
  # way: it runs first, and it would redirect admins before the check.
  skip_before_action :authorize_collection

  respond_to :html

  # @collection is loaded from params[:collection_id] by ApplicationController. It's the
  # Collection on the collection-level pages (index, new, transfer, ...) and the DocumentSet
  # itself on the set's settings pages. A set named by another param is only ever looked up
  # through the checked collection, so a set from another collection isn't found.

  def transfer_form
    require_permission(:collection_owner, @collection)
  end

  def transfer
    require_permission(:collection_owner, @collection)

    source_set = @collection.document_sets.find_by!(slug: params[:source_set])
    target_set = @collection.document_sets.find_by!(slug: params[:target_set])

    if source_set == target_set
      flash[:error] = t('.source_and_target_can_not_be_the_same')
      render action: 'transfer_form', layout: false
      flash.clear
    else
      if params[:status_filter] == 'all'
        works = source_set.works
      else
        works = source_set.works.joins(:work_statistic).where('work_statistics.complete' => 100)
      end

      works.each do |work|
        unless work.document_sets.include? target_set
          work.document_sets << target_set
        end
        if params[:transfer_type] == 'move'
          work.document_sets.delete(source_set)
        end
      end

      # Update next untranscribed page for affected document sets
      source_set.set_next_untranscribed_page
      target_set.set_next_untranscribed_page

      ajax_redirect_to document_sets_path(collection_id: @collection)
    end
  end

  def index
    require_permission(:collection_owner, @collection)

    page = params[:page].presence || 1

    if params[:search]
      @works = @collection.search_works(params[:search]).order(:title).paginate(page: page, per_page: 20)
    else
      @works = @collection.works.order(:title).paginate(page: page, per_page: 20)
    end
  end

  def new
    require_permission(:collection_owner, @collection)

    @document_set = DocumentSet.new
    @document_set.collection = @collection
    respond_with(@document_set)
  end

  def edit_set_collaborators
    require_permission(:collection_owner, @collection)

    @document_set = @collection
    @collaborators = @document_set.collaborators
    @noncollaborators = User.where.not(id: @collaborators.select(:id)).order(:display_name).limit(100)
  end

  def search_collaborators
    require_permission(:collection_owner, @collection)

    @document_set = @collection
    query = "%#{params[:term].to_s.downcase}%"
    excluded_ids = @document_set.collaborators.pluck(:id) + [@document_set.owner.id]
    users = User.where('LOWER(real_name) LIKE :search OR LOWER(email) LIKE :search', search: query)
                .where.not(id: excluded_ids)
                .limit(100)

    render json: { results: users.map { |u| { text: "#{u.display_name} #{u.email}", id: u.id } } }
  end

  def create
    require_permission(:collection_owner, @collection)

    @document_set = DocumentSet.new(document_set_params)
    @document_set.collection = @collection.is_a?(DocumentSet) ? @collection.collection : @collection
    if current_user.account_type != 'Staff'
      @document_set.owner = current_user
    else
      extant_collection = current_user.collections.detect { |c| c.owner.account_type != 'Staff' }
      @document_set.owner = extant_collection.owner
    end
    if @document_set.save
      flash[:notice] = t('.document_created')
      ajax_redirect_to collection_settings_path(@document_set.owner, @document_set)
    else
      render action: 'new'
    end
  end

  def assign_works
    require_permission(:collection_owner, @collection)

    set_work_map = params.to_unsafe_hash[:work_assignment]
    set_work_map&.each_key do |work_id|
      work = @collection.works.find(work_id)
      work.document_sets.clear
      set_work_map[work_id].each_pair do |set_id, add_set|
        work.document_sets << @collection.document_sets.find(set_id) if add_set == 'true'
      end
    end

    # set next untranscribed page for each set now that works may have been added or removed
    @collection.document_sets.each(&:set_next_untranscribed_page)

    redirect_to action: :index, collection_id: @collection.id, page: params[:page]
  end

  def update_works
    require_permission(:collection_owner, @collection)

    collection = @collection.is_a?(DocumentSet) ? @collection.collection : @collection
    document_set = collection.document_sets.friendly.find(update_works_params[:document_set_id])
    @result = DocumentSet::UpdateWorks.new(
      document_set: document_set,
      work_params: update_works_params[:works]
    ).call

    respond_to(&:turbo_stream)
  end

  def update
    require_permission(:collection_owner, @collection)

    collection = @collection.is_a?(DocumentSet) ? @collection.collection : @collection
    @document_set = collection.document_sets.friendly.find(params[:id])

    @result = DocumentSet::Update.new(
      document_set: @document_set,
      document_set_params: document_set_params,
      user: current_user
    ).call

    @document_set = @result.document_set

    respond_to do |format|
      template = case params[:scope]
      when 'edit_privacy'
                   @collaborators = @document_set.collaborators
                   @works_to_restrict_count = works_to_restrict_count
                   'document_sets/update_privacy'
      else
                   'document_sets/update_general'
      end

      format.turbo_stream { render template }
    end
  end

  def settings
    require_permission(:collection_owner, @collection)

    @document_set = @collection
  end

  def settings_privacy
    require_permission(:collection_owner, @collection)

    @document_set = @collection
    @collaborators = @document_set.collaborators
    @works_to_restrict_count = works_to_restrict_count
  end

  def settings_works
    require_permission(:collection_owner, @collection)

    filtered_set_works
    @document_set = @collection

    respond_to do |format|
      format.html
      format.turbo_stream
    end
  end

  def add_set_collaborator
    require_permission(:collection_owner, @collection)

    @document_set = @collection
    collaborator = User.find(params[:collaborator_id])
    @collection.collaborators << collaborator
    if collaborator.notification.add_as_collaborator && SMTP_ENABLED
      begin
        UserMailer.collection_collaborator(collaborator, @collection).deliver!
      rescue StandardError => e
        print "SMTP Failed: Exception: #{e.message}"
      end
    end

    redirect_to collection_edit_set_collaborators_path(@collection.owner, @collection, @document_set)
  end

  def remove_set_collaborator
    require_permission(:collection_owner, @collection)

    @document_set = @collection
    collaborator = User.find(params[:collaborator_id])
    @collection.collaborators.delete(collaborator)

    redirect_to collection_edit_set_collaborators_path(@collection.owner, @collection, @document_set)
  end

  def destroy
    require_permission(:collection_owner, @collection)

    collection = @collection.is_a?(DocumentSet) ? @collection.collection : @collection
    collection.document_sets.friendly.find(params[:id]).destroy

    redirect_to document_sets_path(collection_id: collection), status: :see_other
  end

  private

  def document_set_params
    params.require(:document_set).permit(:visibility, :title, :description, :picture, :slug)
  end

  def filtered_set_works
    @ordering = (params[:order] || 'ASC').downcase.to_sym
    @ordering = [:asc, :desc].include?(@ordering) ? @ordering : :desc

    set_works = @collection.works
    collection_works = @collection.collection.works

    works_scope = if params[:show] == 'included'
                    set_works
    elsif params[:show] == 'not_included'
                    collection_works.where.not(id: set_works.select(:id))
    else
                    collection_works
    end

    works_scope = works_scope.includes(:work_statistic).reorder(title: @ordering)

    if params[:search]
      query = "%#{params[:search].to_s.downcase}%"
      works_scope = works_scope.where(
        'LOWER(works.title) LIKE :search OR LOWER(works.searchable_metadata) like :search',
        search: "%#{query}%"
      )
    end

    works_scope = works_scope.distinct.paginate(page: params[:page], per_page: DEFAULT_WORKS_PER_PAGE)
    @works = works_scope
    @set_work_ids = set_works.pluck(:id)
  end

  def update_works_params
    params.permit(:document_set_id, works: {})
  end

  def works_to_restrict_count
    @document_set.works
                 .joins(:work_statistic)
                 .where(work_statistics: { complete: 100 }, restrict_scribes: false)
                 .count
  end
end
