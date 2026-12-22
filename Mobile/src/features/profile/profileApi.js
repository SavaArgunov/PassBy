import { apiRequest } from '../../api.js'
import { profilePath, validateProfile } from './profileModel.js'
import { searchPath, parseOrderPage } from './orderSearchModel.js'

export const profileApi = {
  publicProfile: async (id, role) => validateProfile(await apiRequest(profilePath(id, role)), id, role),
  reviews: (id, role, page = 1, sortBy = 'dateDesc') => {
    if (!Number.isSafeInteger(page) || page < 1 || page > 1000000) throw new Error('Некоректна сторінка.')
    if (!['dateDesc', 'dateAsc'].includes(sortBy)) throw new Error('Некоректне сортування.')
    return apiRequest(`${profilePath(id, role, 'reviews')}&page=${page}&pageSize=20&sortBy=${sortBy}`)
  },
}

export const statisticsApi = {
  mine: () => apiRequest('/api/statistics/me'),
  geography: () => apiRequest('/api/statistics/me/geography'),
}

export const publishedOrdersApi = {
  search: async (page, sortBy) => {
    return parseOrderPage(await apiRequest(searchPath(page, sortBy)), page)
  },
}
