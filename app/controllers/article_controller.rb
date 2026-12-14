class ArticleController < ApplicationController
  ARTICLES_BATCH_SIZE = 900

  include AbstractXmlController
  include AbstractXmlHelper

  skip_before_action :verify_authenticity_token, only: [:relationship_graph]
  before_action :authorized?, except: [:list, :items, :show, :tooltip, :graph, :relationship_graph]

  def tooltip
    render partial: 'tooltip'
  end

  def list
    base_articles = @collection.articles
    @categories = Category.recursive_tree_for(@collection.is_a?(DocumentSet) ? @collection.collection_id : @collection.id)
    @categories_tree = @categories.group_by(&:parent_id)
    @has_uncategorized = base_articles.left_outer_joins(:categories).where(categories: { id: nil }).exists?

    if params[:selected_category_id] == 'uncategorized'
      @selected_category = 'uncategorized'
      @articles_exist = @has_uncategorized
      @ancestor_ids = []
    elsif params[:selected_category_id].present?
      @selected_category = @categories.find { |category| category.id == params[:selected_category_id].to_i }
      @articles_exist = base_articles.joins(:categories).where(categories: { id: @selected_category.id }).exists?
      @ancestor_ids = Category.ancestors_for(@selected_category.id).pluck(:id)
    else
      @selected_category = @categories_tree.dig(nil)&.first
      if @selected_category.present?
        @articles_exist = base_articles.joins(:categories).where(categories: { id: @selected_category.id }).exists?
        @ancestor_ids = Category.ancestors_for(@selected_category.id).pluck(:id)
      else
        @articles_exist = false
        @ancestor_ids = []
      end
    end

    respond_to do |format|
      format.html
      format.turbo_stream
    end
  end

  def items
    articles_scope = @collection.articles.includes(:categories)
    @batch = params[:batch].to_i
    @timestamp = params[:timestamp]

    if params[:selected_category_id] == 'uncategorized'
      @category = 'uncategorized'
      articles_scope = articles_scope.where(categories: { id: nil })
    else
      @category = @collection.categories.find(params[:selected_category_id])
      articles_scope = articles_scope.where(categories: { id: @category.id })
    end

    @next_batch = @batch + 1 if articles_scope.count > (@batch + 1) * ARTICLES_BATCH_SIZE

    article_ids = Article.sort_vertically(articles_scope.pluck(:id))
    paged_article_ids = article_ids[@batch * ARTICLES_BATCH_SIZE, ARTICLES_BATCH_SIZE] || []
    @articles = Article.where(id: paged_article_ids)
                       .order(Arel.sql("FIELD(id, #{paged_article_ids.join(',')})"))

    render turbo_stream: turbo_stream.replace(
      "lazy_items_#{@timestamp}", partial: 'items', locals: { articles: @articles, category: @category, timestamp: @timestamp }
    )
  end

  def page_counts
    article = @collection.articles.find(params[:article_id])
    count = article.page_article_links.count

    render turbo_stream: turbo_stream.replace(
      "lazy_item_#{article.id}_#{params[:timestamp]}", partial: 'page_counts', locals: { count: count }
    )
  end

  def delete
    result = Article::Destroy.new(
      article: @article,
      collection: @collection,
      user: current_user
    ).call

    if result.success?
      redirect_to collection_subjects_path(@collection.owner, @collection)
    else
      flash[:alert] = result.message || t('errors.error')
      redirect_to collection_article_show_path(@collection.owner, @collection, @article.id)
    end
  end

  def edit
    @sex_autocomplete=@collection.articles.distinct.pluck(:sex).select { |e| !e.blank? }
    @race_description_autocomplete=@collection.articles.distinct.pluck(:race_description).select { |e| !e.blank? }
  end

  def update
    if params[:save]
      result = Article::Update.new(
        article: @article,
        article_params: article_params,
        user: current_user
      ).call

      if result.success?
        record_deed

        flash[:notice] = result.notice
        redirect_to collection_article_edit_path(@collection.owner, @collection, @article)
      else
        @article = result.article
        @duplicate_article = exact_title_duplicate(@article)
        render :edit, status: :unprocessable_entity
      end
    elsif params[:autolink]
      @article.source_text = autolink(@article.source_text)

      flash[:notice] = t('.subjects_auto_linking')
      render :edit
    else
      # Default to redirect
      redirect_to collection_article_edit_path(@collection.owner, @collection, @article)
    end
  end

  def article_category
    categories = Category.where(id: params[:category_ids])
    @article.categories = categories
    @article.save!

    respond_to(&:turbo_stream)
  end

  def combine_duplicate
    Article::Combine.new(
      article: @article,
      from_article_ids: params[:from_article_ids],
      user: current_user
    ).call

    flash[:notice] = t('.selected_subjects_combined', title: @article.title)
    redirect_to collection_article_edit_path(@collection.owner, @collection, @article)
  end

  def graph
    redirect_to action: :show, article_id: @article.id
  end

  def relationship_graph
    context = @document_set || @collection
    if context.is_a?(DocumentSet)
      return head :not_found unless @article.collection_id == context.collection_id

      works = context.works.where(collection_id: context.collection_id).reorder(nil)
      return head :not_found unless @article.works.where(id: works.select(:id)).exists?

      # Set membership can change and the article attachment is shared by all contexts.
      no_store
      graph = relationship_graph_data(context, works: works).to_json
    else
      unless @article.d3js_attachment.attached?
        @article.d3js_attachment.attach(
          io: StringIO.new(relationship_graph_data(context).to_json),
          filename: "#{@article.id}.d3.js",
          content_type: 'application/javascript'
        )
      end

      graph = @article.d3js_attachment.download
    end

    send_data graph, type: 'application/javascript; charset=utf-8', disposition: 'inline'
  end

  def show
    # Handle missing article_id parameter (e.g., from crawlers)
    if @article.nil?
      head :bad_request
      return
    end

    unless @article.graph_attachment.attached?
      sql =
        'SELECT count(*) as link_count, '+
        'a.title as title, '+
        'a.id as article_id '+
        'FROM page_article_links to_links '+
        'INNER JOIN page_article_links from_links '+
        '  ON to_links.page_id = from_links.page_id '+
        'INNER JOIN articles a '+
        '  ON from_links.article_id = a.id '+
        "WHERE to_links.article_id = #{@article.id} "+
        " AND from_links.article_id != #{@article.id} "
      sql += 'GROUP BY a.title, a.id '
      logger.debug(sql)
      article_links = Article.connection.select_all(sql)
      link_total = 0
      link_max = 0
      count_per_rank = { 0 => 0 }
      article_links.each do |l|
        link_count = l['link_count'].to_i
        link_total += link_count
        link_max = [link_count, link_max].max

        count_per_rank[link_count] ||= 0
        count_per_rank[link_count] += 1
      end

      min_rank = 0
      # now we know how many articles each link count has, as well as the size
      if params[:min_rank]
        # use the min rank from the params
        min_rank = params[:min_rank].to_i
      else
        # calculate whether we should reduce the rank
        num_articles = article_links.count
        while num_articles > DEFAULT_ARTICLES_PER_GRAPH && min_rank < link_max
          # remove the outer rank
          num_articles -= count_per_rank[min_rank] || 0 # hash is sparse
          min_rank += 1
          logger.debug("DEBUG: \tnum articles now #{num_articles}\n")
        end
      end

      dot_source = render_to_string(
        partial: 'graph',
        layout: false,
        locals: {
          article_links: article_links,
          link_total: link_total,
          link_max: link_max,
          min_rank: min_rank
        },
        formats: [:dot]
      )

      dot_file    = Tempfile.new(["#{@article.id}-", '.dot'])
      dot_out     = Tempfile.new(["#{@article.id}-", '.png'])
      dot_out_map = Tempfile.new(["#{@article.id}-", '.map'])

      begin
        dot_file.write(dot_source)
        dot_file.close
        dot_out.close
        dot_out_map.close

        system "#{Rails.application.config.neato} -Tcmapx -o#{dot_out_map.path} -Tpng #{dot_file.path} -o #{dot_out.path}"

        File.open(dot_out.path, 'rb') do |f|
          @article.graph_attachment.attach(
            io: f,
            filename: "#{@article.id}.png",
            content_type: 'image/png'
          )
        end

        File.open(dot_out_map.path, 'r') do |f|
          @article.map_attachment.attach(
            io: f,
            filename: "#{@article.id}.map",
            content_type: 'text/html'
          )
        end
      ensure
        dot_file.unlink
        dot_out.unlink
        dot_out_map.unlink
      end

      discard_unsaved_graph_attachments
    end

    session[:col_id] = @collection.slug
  end

  # display the article upload form
  def upload_form
  end

  # TODO: Move to async job if performance is slow
  def subject_upload
    file = params[:upload][:file]

    result = Article::ImportCsv.new(
      file: file.tempfile,
      collection: @collection,
      original_filename: file.original_filename
    ).call

    if result.success?
      redirect_to collection_subjects_path(@collection.owner, @collection)
    else
      flash[:error] = t('.csv_file_must_contain_headers')
      redirect_to article_upload_form_path(@collection)
    end
  end

  def upload_example
    example = File.read(File.join(Rails.root, 'app', 'views', 'static', 'subject_example.csv'))
    send_data example, filename: 'subject_example.csv'
  end

  protected

  def record_deed
    deed = Deed.new
    deed.article = @article
    deed.deed_type = DeedType::ARTICLE_EDIT
    deed.collection = @article.collection
    deed.user = current_user
    deed.save!
    update_search_attempt_contributions
  end

  private

  def collection_visible?
    return super unless action_name == 'relationship_graph'

    context = @document_set || @collection
    if context.is_a?(DocumentSet)
      return false unless @collection == context || @collection == context.collection

      return document_set_visible?(context)
    end

    return true if @collection.is_a?(Collection) && (@collection.is_public || @collection.api_access?)

    super
  end

  def document_set_visible?(document_set)
    if action_name == 'relationship_graph' && !user_signed_in?
      parent_collection = document_set.collection
      return true if parent_collection&.visibility_private? && parent_collection.api_access?
    end

    super
  end

  def relationship_graph_data(context, works: nil)
    article_links = []
    article_nodes = []
    source_links = @article.source_article_links.includes(:target_article)
    target_links = @article.target_article_links.includes(:source_article)

    if works
      set_article_ids = context.articles.where(articles: { collection_id: context.collection_id })
                               .where(works: { id: works.select(:id) }).reorder(nil).select('articles.id')
      source_links = source_links.where(target_article_id: set_article_ids)
      target_links = target_links.where(source_article_id: set_article_ids)
    end

    source_links.each do |link|
      article_nodes << link.target_article
      article_links << link.target_article_id
    end
    target_links.each do |link|
      article_nodes << link.source_article
      article_links << link.source_article_id
    end
    document_nodes = []
    center_article_to_document_links = []
    second_document_to_article_links = []
    pages_are_meaningful = works ? works.where(pages_are_meaningful: true).exists? : context.pages_are_meaningful?
    if pages_are_meaningful
      document_association = @article.pages
      document_association = document_association.where(work_id: works.select(:id)) if works
    else
      document_association = @article.works
      document_association = document_association.where(id: works.select(:id)) if works
    end

    document_association.each do |document|
      document_nodes << document
      center_article_to_document_links << document.id
      related_articles = document.articles
      related_articles = related_articles.where(articles: { collection_id: context.collection_id }) if works
      related_articles.each do |article|
        article_nodes << article
        second_document_to_article_links << [document.id, article.id]
      end
    end

    # now construct the JSON response
    nodes=[]
    nodes << {
      'id' => "S#{@article.id}",
      'title' => @article.title,
      'group' => @article.title,
      'link' => collection_article_show_url(context.owner, context, @article) }
    article_nodes.uniq.each do |article|
      if article != @article
        nodes << {
          'id' => "S#{article.id}",
          'title' => article.title,
          'group' => article.categories.first&.title,
          'link' => collection_article_show_url(context.owner, context, article)
        }
      end
    end
    if pages_are_meaningful
      document_nodes.uniq.each do |page|
        nodes << {
          'id' => "D#{page.id}",
          'title' => page.title + ' in ' + page.work.title,
          'group' => 'Documents',
          'link' => collection_display_page_path(context.owner, context, page.work, page),
          'identifier' => page.work.identifier
        }
      end
    else
      document_nodes.uniq.each do |work|
        nodes << {
          'id' => "D#{work.id}",
          'title' => work.title,
          'group' => 'Documents',
          'link' => collection_read_work_url(context.owner, context, work),
          'identifier' => work.identifier
        }
      end
    end

    links = []
    article_links.tally.each do |article_id, link_count|
      links << {
        'source'=>"S#{@article.id}",
        'target'=>"S#{article_id}",
        'value'=>link_count,
        'group'=>'direct'
      }
    end
    center_article_to_document_links.tally.each do |work_id, link_count|
      links << {
        'source'=>"S#{@article.id}",
        'target'=>"D#{work_id}",
        'value'=>link_count,
        'group'=>'mentioned in'
      }
    end
    second_document_to_article_links.tally.each do |link_pair, link_count|
      work_id, second_article_id = link_pair
      links << {
        'source'=>"D#{work_id}",
        'target'=>"S#{second_article_id}",
        'value'=>link_count,
        'group'=>'mentions'
      }
    end

    { 'nodes' => nodes, 'links' => links }
  end

  def exact_title_duplicate(article)
    return unless article.errors.details[:title].any? { |error| error[:error] == :taken }

    @collection.articles
               .where.not(id: article.id)
               .where('LOWER(title) = LOWER(?)', article.title)
               .first
  end

  def authorized?
    redirect_to dashboard_path unless user_signed_in?
  end

  # ActiveStorage#attach on a persisted record saves it; when that save fails
  # (e.g. the article no longer passes validation) the attachments stay in
  # memory with unsaved blobs and the view blows up with
  # "Cannot get a signed_id for a new record". Drop them so the page still renders.
  def discard_unsaved_graph_attachments
    return if @article.graph_attachment.blob&.persisted? && @article.map_attachment.blob&.persisted?

    logger.warn("Could not persist relationship graph for article #{@article.id}: #{@article.errors.full_messages.to_sentence}")
    @article.reload
  end

  def article_params
    params.require(:article).permit(:title, :uri, :short_summary, :source_text, :latitude, :longitude, :birth_date, :death_date, :race_description, :sex, :bibliography, :begun, :ended, category_ids: [])
  end
end
